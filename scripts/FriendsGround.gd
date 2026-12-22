class_name FriendsGround
extends RefCounted
## The ground a standing friendly block holds, as the guide of a marching block sees it
## (MarchRoundFriends): the box its men stand in, squared to its own front, where they stood when
## the last soldier tick ended. A man cut off from it by others is one man to pass, not ground.


## Take the ground of every one of `units` once the bodies have come to rest (Battle._on_soldier_tick):
## the angle of its grid, and its box if it stands, not going on at more than a man at rest does
## (Unit._approach_velocity, SoldierBodies.REST_SPEED): the sim's own reading, as no source says when a
## block stands. That travel is the pace its guide is set to walk, not where its men get: one held by
## rock or other blocks with its order in hand reads as on the march, as does one about to march off
## (MarchingOff), and one pressed in contact, that routs or strikes reads as standing. What moves
## or kills men later in the tick shows at the next, so every guide sees the same ground.
static func take(units: Array) -> void:
	for o in units:
		var u: Unit = o as Unit
		if u == null:
			continue
		u._grid_angle_at_step = u.soldier_block_world_angle()
		var stands: bool = not goes_on(u) and not MarchingOff.about_to(u, units)
		u._ground_box = _box(u) if stands else Rect2()
		u._march_box = _box(u) if not stands and _followed(u, units) else Rect2()


static func goes_on(u: Unit) -> bool:
	return u._approach_velocity.length() > SoldierBodies.REST_SPEED


## Whether a friend with a march in hand is near enough to `u` to come up on it: within the two blocks'
## half-diagonals and the ground the friend needs to pull up in.
static func _followed(u: Unit, units: Array) -> bool:
	for o in units:
		var f: Unit = o as Unit
		if f == null or f == u or f.team != u.team or not f.has_move_target:
			continue
		var near: float = u._pivot_radius() + f._pivot_radius() + 2.0 * f.rank_pitch_wu() \
				+ f.move_speed * f.move_speed / maxf(1.0, 2.0 * f.arrival_brake_rate())
		if f.position.distance_squared_to(u.position) <= near * near:
			return true
	return false


## The box the men of `u` stand in, bodies and all, in the frame turned by its grid's angle: a field
## point p lies in it at p.rotated(-Unit._grid_angle_at_step). A man whose body does not touch the
## ground the block's places cover (those the bodies stepped for this tick) is none of it. No area with
## no man there.
static func _box(u: Unit) -> Rect2:
	var n: int = u._sim_soldier_pos.size()
	if n == 0:
		return Rect2()
	var places: PackedVector2Array = u._step_slots_for_couple if u._step_slots_for_couple.size() == n \
			else u.soldier_world_slots(n)
	var square := Transform2D(-u._grid_angle_at_step, Vector2.ZERO)
	var body: float = u.soldier_body_radius()
	# A body is on a place's ground within one radius of it, and touches that ground within two.
	var touching: Rect2 = _around(square * places).grow(2.0 * body)
	var men := PackedVector2Array()
	for p in square * u._sim_soldier_pos:
		if touching.has_point(p):
			men.append(p)
	return Rect2() if men.is_empty() else _around(men).grow(body)


static func _around(points: PackedVector2Array) -> Rect2:
	var out := Rect2(points[0], Vector2.ZERO)
	for p in points:
		out = out.expand(p)
	return out


## The friendly blocks standing as `unit` sees them: each stood at the last soldier tick (take). Not
## one whose ranks the guide himself stands in: there is no way round that, and his men can only go
## out through it. Nor one with no bodies out. A far block, which has none out itself, sees none. Nor
## does a guide whose order names a friend, to relieve, reinforce or support it: he goes by that order
## alone, led round no friend, as before any block went round friends (UnitRelief, UnitReinforce). He
## reads only his own order, and others only by their ground: a host on the march goes round a reserve
## that stands, halted or told to come up but not yet stepped off. No source tells of this: it is the
## sim's own reading.
static func standing(unit: Unit) -> Array[Unit]:
	var out: Array[Unit] = []
	if not unit.is_inside_tree() or unit.tier == FormationTier.FAR or _sent_to_a_friend(unit):
		return out
	for node in unit.get_tree().get_nodes_in_group("units"):
		var f: Unit = node as Unit
		if f != null and f != unit and f.team == unit.team and f._ground_box.has_area() \
				and not f._ground_box.has_point(unit.position.rotated(-f._grid_angle_at_step)):
			out.append(f)
	return out


## The friendly blocks on the march near `unit`, as they stood at the last soldier tick (take): none for
## the guides who see none standing.
static func marching(unit: Unit) -> Array[Unit]:
	var out: Array[Unit] = []
	if not unit.is_inside_tree() or unit.tier == FormationTier.FAR or _sent_to_a_friend(unit):
		return out
	for node in unit.get_tree().get_nodes_in_group("units"):
		var f: Unit = node as Unit
		if f != null and f != unit and f.team == unit.team and f._march_box.has_area():
			out.append(f)
	return out


## The uids of the friends still standing whose ground `unit`'s guide looked at when he last looked for
## his way (KeptWay), as his march ends (Unit.march_seen). None off that way.
static func seen(unit: Unit) -> PackedInt32Array:
	var looked: PackedInt32Array = unit._kept_way.get("friends", PackedInt32Array())
	return PackedInt32Array(standing(unit).map(func(f: Unit) -> int: return f.uid).filter(
			func(uid: int) -> bool: return looked.has(uid)))


## Whether each friend of Unit.march_seen still stood at the last soldier tick (take), whatever orders
## `unit` has had since: what its leader reads to know the ground its march ended by is unchanged.
static func still_stand(unit: Unit) -> bool:
	var left: Array = Array(unit.march_seen)
	for node in unit.get_tree().get_nodes_in_group("units"):
		var f: Unit = node as Unit
		if f != null and f._ground_box.has_area():
			left.erase(f.uid)
	return left.is_empty()


## Whether `unit`'s order names a friend still on the field (Order.target_uid), as a relief, a
## reinforcement or a support does.
static func _sent_to_a_friend(unit: Unit) -> bool:
	if unit.current_order == null or unit.current_order.target_uid < 0:
		return false
	for node in unit.get_tree().get_nodes_in_group("units"):
		var f: Unit = node as Unit
		if f != null and f != unit and f.uid == unit.current_order.target_uid and f.team == unit.team:
			return true
	return false
