class_name MarchingOff
extends RefCounted
## Whether a friendly block that has not stepped off yet is about to (FriendsGround): the ground it
## stands on is no ground to go round, nor to halt short of. Blocks ordered off together each turn and
## step off in their own time, and every one hears the signal, so the first to look does not take the
## rest for a block that stays. No source read so far tells of this: it is the sim's own reading.


## Whether `u` is about to march off: it hears its order still, or turns or forms for it, which each end
## by themselves; or its guide has the way open, or has yet to look. He may hold back behind one of
## `units` (KeepBehind): that one goes on, or stays, and then he looks for a way round it. Those who
## hold back for each other stand, as does one who lets a friend go by first (GivesWay).
static func about_to(u: Unit, units: Array) -> bool:
	if u.state == Unit.State.FIGHTING or u.state == Unit.State.ROUTING \
			or u.current_order == null or u.current_order.type != Order.Type.MOVE:
		return false
	if _readies(u):
		return true
	if FordTurn.waits_for(u, u.move_target) != null:
		return false   # it stands on its bank till the other is over
	if u._gives_way_to >= 0 or u._waits_for_mark or not u.has_move_target or u._kept_way.has("points") and u._kept_way["points"].is_empty():
		return false
	var asked: Array[Unit] = []
	var f: Unit = u
	while f != null and f.has_move_target and not FriendsGround.goes_on(f):
		if f in asked:
			return false
		asked.append(f)
		f = _held_up_by(f, units)
	return true


static func _readies(u: Unit) -> bool:
	return u._order_response_timer > 0.0 or u._reform_holding() or u.is_wheeling() \
			or u.is_order_turning() and u.current_order.phase != Order.Phase.RETURN_TURN


static func _held_up_by(u: Unit, units: Array) -> Unit:
	for o in units:
		var f: Unit = o as Unit
		if f != null and f.uid == u._held_up_by:
			return f
	return null
