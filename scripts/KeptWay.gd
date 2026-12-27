class_name KeptWay
## The way a guide has found past the friends and the rock (MarchRoundFriends), as he keeps to it from
## tick to tick. He looks for one when he sets off, when one of the friends whose ground he looked at
## for it marches off, when the room his block needs changes, and when the way he is on closes. What is
## left of a shortest way is the shortest still while those friends stand where they stood: one he did
## not look at lay off it and off his mark, and one who halts across it closes it. One who shuffles
## aside and opens a shorter way does not draw him off his own. With no way open he looks again each
## tick: one may open as he moves, and nothing else tells him when.


## The way for `unit` to `to`, looked for afresh: "points" to head for in turn, none where no way is
## open; "round", whether a friend's box (`theirs`) or deep water bent it; and "off", where it has to step off first to
## turn (StepOff).
static func look(unit: Unit, to: Vector2, ways: RouteRoundBoxes, theirs: Array[KeepOffBox]) -> Dictionary:
	var points: PackedVector2Array = ways.find(unit.position, to)
	return StepOff.first(unit, to, ways, {"points": points,
			"round": ways.rounded.any(func(b: KeepOffBox) -> bool: return ways.water.has(b) or theirs.has(b))})


## The way `unit` keeps to (Unit._kept_way, replaced whole and never written into), as far as he has come
## along it; empty where he must look for one afresh.
static func still(unit: Unit, to: Vector2, ways: RouteRoundBoxes, friends: Array[Unit]) -> Dictionary:
	var way: Dictionary = unit._kept_way
	if way.get("seen", PackedVector2Array()) == _seen(to, ways) and Array(way["friends"]).all(
			func(uid: int) -> bool: return friends.any(func(f: Unit) -> bool: return f.uid == uid)):
		var points: PackedVector2Array = way["points"]
		var passed: int = 0
		while passed < points.size() - 1 and not StepOff.under_way(unit, way, points[passed]) \
				and _come_to(unit, way["from"], points[passed]) \
				and is_open(ways, unit.position, points.slice(passed + 1, passed + 2)):
			passed += 1
		points = points.slice(passed)
		if points.is_empty():
			return {}
		var narrow: bool = NarrowWay.passing(unit)   # little room to stray in: he keeps to the line of the leg
		var from: Vector2 = way["from"] if narrow and passed == 0 else unit.position
		var aim: Vector2 = _on_line(from, points[0], unit) if narrow else points[0]
		if is_open(ways, from, points) and is_open(ways, unit.position, PackedVector2Array([aim])):
			unit._kept_way = way.merged({"points": points, "from": from, "aim": aim}, true)
			return unit._kept_way
	return {}


## Whether `unit` may turn off the leg from..to: on its own front wherever the next one is open; on its way
## through a gap only at the end, for that is where the last of its many ranks is out.
static func _come_to(unit: Unit, from: Vector2, to: Vector2) -> bool:
	return not NarrowWay.passing(unit) \
			or (to - unit.position).dot(from.direction_to(to)) <= unit.soldier_body_radius()


## The point of the leg from..to that the guide makes for, `ahead` files' width on along it from where the
## block is: he keeps on the line of the leg, so that a block that turned wide or was jostled off it
## comes back to it. It faces along the leg meanwhile (heading), and steps back to the line aslant.
static func _on_line(from: Vector2, to: Vector2, unit: Unit, ahead: float = 2.0) -> Vector2:
	return Geometry2D.get_closest_point_to_segment(unit.position, from, to).move_toward(to,
			ahead * unit.file_pitch_wu())


## Which way `unit` faces as its guide leads it through a gap to `aim`: along the leg of the way he
## keeps to, or straight at a point that is not on one, or on one its guide found as its men kept on each other (GuideGap).
static func heading(unit: Unit, aim: Vector2) -> Vector2:
	var way: Dictionary = unit._kept_way
	var leg: Vector2 = way["points"][0] - way["from"] if way.has("from") and way.get("aim", Vector2.INF) == aim else Vector2.ZERO
	return leg.normalized() if leg.length_squared() > 1.0 else unit.position.direction_to(aim)   # tuned in wu


## Keep to the way `found` (look), with "from", where its first leg starts; "aim", the point he makes for
## on it; "seen", the mark and the room his block needed when he looked; and "friends", the uids of those
## whose ground he looked at: went round or weighed (RouteRoundBoxes.rounded), or his mark lies on. With no
## way open, those he halts short of take their place (HaltShort.short_of).
static func take(unit: Unit, to: Vector2, ways: RouteRoundBoxes, theirs: Array[KeepOffBox],
		friends: Array[Unit], found: Dictionary) -> Dictionary:
	var looked := PackedInt32Array(range(friends.size()).filter(func(i: int) -> bool:
			return ways.rounded.has(theirs[i]) or theirs[i].holds(to)
	).map(func(i: int) -> int: return friends[i].uid))
	unit._kept_way = found.merged({"seen": _seen(to, ways), "friends": looked, "from": unit.position}, true)
	return unit._kept_way


static func _seen(to: Vector2, ways: RouteRoundBoxes) -> PackedVector2Array:
	return PackedVector2Array([to, Vector2(ways.clearance, ways.corner_clearance)])


## Whether the way from `from` through `points` is clear of every box.
static func is_open(ways: RouteRoundBoxes, from: Vector2, points: PackedVector2Array) -> bool:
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
