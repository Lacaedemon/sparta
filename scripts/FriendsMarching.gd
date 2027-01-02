class_name FriendsMarching
extends RefCounted
## The friendly blocks on the march that the guide of one coming up behind them sees (KeepBehind): the
## ground their men hold as they go (FriendsGround), read only where another is near enough to need it. A
## block opening its files beside one sees it too (GroundTaken).


## Whether a friend with a march, a foe he is sent at, an explicatio or a ward (ByHisWard) in hand is near enough
## to `u` to come up on it: within the two blocks' half-diagonals and the ground the friend needs to pull up in.
static func followed(u: Unit, units: Array) -> bool:
	for o in units:
		var f: Unit = o as Unit
		if f == null or f == u or f.team != u.team or not (f.has_move_target or f.target_enemy != null \
				or f.explicatio_drill_active() or ByHisWard.guards(f)):
			continue
		var reach: float = u._pivot_radius() + f._pivot_radius() + 2.0 * f.rank_pitch_wu() \
				+ f.move_speed * f.move_speed / maxf(1.0, 2.0 * f.arrival_brake_rate())
		if f.position.distance_squared_to(u.position) <= reach * reach:
			return true
	return false


## The friendly blocks on the march near `unit`, as they stood at the last soldier tick (take): none for
## the guides who see none standing.
static func near(unit: Unit) -> Array[Unit]:
	var out: Array[Unit] = []
	if not unit.is_inside_tree() or unit.tier == FormationTier.FAR or FriendsGround.sent_to(unit) != null:
		return out
	for node in unit.get_tree().get_nodes_in_group("units"):
		var f: Unit = node as Unit
		if f != null and f != unit and f.team == unit.team and f._march_box.has_area():
			out.append(f)
	return out
