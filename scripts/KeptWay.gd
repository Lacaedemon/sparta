class_name KeptWay
## The way a guide has found past the friends and the rock (MarchRoundFriends), as he keeps to it from
## tick to tick. He looks for one when he sets off, when one of the friends whose ground he looked at
## for it marches off, when the room his block needs changes, and when the way he is on closes. What is
## left of a shortest way is the shortest still while those friends stand where they stood: one he did
## not look at lay off it and off his mark, and one who halts across it closes it. One who shuffles
## aside and opens a shorter way does not draw him off his own. With no way open he looks again each
## tick: one may open as he moves, and nothing else tells him when.


## The way for `unit` to `to`, looked for afresh: "points" to head for in turn, none where no way is
## open; and "round", whether a friend's box (`theirs`) bent it.
static func look(unit: Unit, to: Vector2, ways: RouteRoundBoxes, theirs: Array[KeepOffBox]) -> Dictionary:
	var points: PackedVector2Array = ways.find(unit.position, to)
	return {"points": points, "round": theirs.any(func(b: KeepOffBox) -> bool: return ways.rounded.has(b))}


## The way `unit` keeps to (Unit._kept_way, replaced whole and never written into), as far as he has come
## along it; empty where he must look for one afresh.
static func still(unit: Unit, to: Vector2, ways: RouteRoundBoxes, friends: Array[Unit]) -> Dictionary:
	var way: Dictionary = unit._kept_way
	if way.get("seen", PackedVector2Array()) == _seen(to, ways) and Array(way["friends"]).all(
			func(uid: int) -> bool: return friends.any(func(f: Unit) -> bool: return f.uid == uid)):
		var points: PackedVector2Array = way["points"]
		var passed: int = 0
		while passed < points.size() - 1 and _open(ways, unit.position, points.slice(passed + 1, passed + 2)):
			passed += 1
		points = points.slice(passed)
		if not points.is_empty() and _open(ways, unit.position, points):
			unit._kept_way = way.merged({"points": points}, true)
			return unit._kept_way
	return {}


## Keep to the way `found` (look), with "seen", the mark and the room his block needed when he looked;
## and "friends", the uids of those whose ground he looked at: went round or weighed
## (RouteRoundBoxes.rounded), or his mark lies on. With no way open, those he halts short of take their
## place (HaltShort.short_of).
static func take(unit: Unit, to: Vector2, ways: RouteRoundBoxes, theirs: Array[KeepOffBox],
		friends: Array[Unit], found: Dictionary) -> Dictionary:
	var looked := PackedInt32Array(range(friends.size()).filter(func(i: int) -> bool:
			return ways.rounded.has(theirs[i]) or theirs[i].holds(to)
	).map(func(i: int) -> int: return friends[i].uid))
	unit._kept_way = found.merged({"seen": _seen(to, ways), "friends": looked}, true)
	return unit._kept_way


static func _seen(to: Vector2, ways: RouteRoundBoxes) -> PackedVector2Array:
	return PackedVector2Array([to, Vector2(ways.clearance, ways.corner_clearance)])


## Whether the way from `from` through `points` is clear of every box.
static func _open(ways: RouteRoundBoxes, from: Vector2, points: PackedVector2Array) -> bool:
	for to in points:
		var room: float = ways.room_on(from, to)
		for box in ways.boxes:
			if box.bars(from, to, room):
				return false
		from = to
	return true


## The uids of the friends still standing whose ground `unit`'s guide looked at when he last looked for
## his way, as his march ends (Unit.march_seen). None off that way.
static func seen(unit: Unit) -> PackedInt32Array:
	var looked: PackedInt32Array = unit._kept_way.get("friends", PackedInt32Array())
	return PackedInt32Array(FriendsGround.standing(unit).map(func(f: Unit) -> int: return f.uid).filter(
			func(uid: int) -> bool: return looked.has(uid)))
