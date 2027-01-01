class_name GivesWay
extends RefCounted
## Friendly blocks on the march that come up on each other from opposite sides hold back for each other
## (KeepBehind), and none has standing ground to go round. So one goes first: the leader before it halts
## his men and stands till it has gone by, and it goes round them as round any block that stands
## (MarchRoundFriends). The block with the fewest men goes first, having the shortest way round, and of
## equals the one that was drawn up first (Unit.uid). At a ford it is FordTurn that says who waits, and one
## who has come over goes on before one who has yet to: he stands where that one is to go. No
## source read so far tells how two friendly blocks settled it: this is the sim's own reading.


## Settle who gives way among `units` once the bodies have come to rest (FriendsGround.take): one who
## gave way goes on again once the other has gone by. His leader looks at his way afresh then: one he found
## while the other stood before him goes round ground that is free now.
static func take(units: Array) -> void:
	for o in units:
		var u: Unit = o as Unit
		if u != null and u._gives_way_to >= 0 and not _still_comes(_by_uid(u._gives_way_to, units), u):
			u._gives_way_to = -1
			u.guide_way = PackedVector2Array()
	for o in units:
		var u: Unit = o as Unit
		if u != null:
			var ring: Array[Unit] = _ring(u, units)
			if not ring.is_empty() and ring.all(func(m: Unit) -> bool: return m._gives_way_to < 0 and not _waits_at_a_ford(m)):
				var first: Unit = ring[0]
				for m in ring:
					if _goes_before(m, first):
						first = m
				_by_uid(first._held_up_by, units)._gives_way_to = first.uid


## Whether `m` goes before `u`, both held up by each other.
static func _goes_before(m: Unit, u: Unit) -> bool:
	if FordTurn.has_come_over(m, u) != FordTurn.has_come_over(u, m):
		return FordTurn.has_come_over(m, u)
	return m.soldiers < u.soldiers or m.soldiers == u.soldiers and m.uid < u.uid


## Whether `f` still has `u`, who gives way to it, before it on its march: short of its mark, that is. One who stands
## beyond that, close by it, would keep `f` off it by standing on.
static func _still_comes(f: Unit, u: Unit) -> bool:
	return f != null and _marches(f) and _marches(u) and not _waits_at_a_ford(f) \
			and (u.position - f.position).dot(f.move_target - f.position) > 0.0 \
			and (f.move_target - u.position).dot(f.move_target - f.position) > 0.0


static func _waits_at_a_ford(u: Unit) -> bool:
	return FordTurn.waits_for(u, u.move_target) != null


static func _marches(u: Unit) -> bool:
	return u.has_move_target and not u._waits_for_mark and u.state != Unit.State.FIGHTING and u.state != Unit.State.ROUTING


## The blocks who hold back for each other round to `u` again, `u` first: none if it is not held up so.
static func _ring(u: Unit, units: Array) -> Array[Unit]:
	var out: Array[Unit] = []
	var f: Unit = u
	while f != null and _marches(f) and f._held_up_by >= 0 and not f in out:
		out.append(f)
		f = _by_uid(f._held_up_by, units)
	if f != u:
		out.clear()
	return out


static func _by_uid(uid: int, units: Array) -> Unit:
	for o in units:
		var f: Unit = o as Unit
		if f != null and f.uid == uid:
			return f
	return null
