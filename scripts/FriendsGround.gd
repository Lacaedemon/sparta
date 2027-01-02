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
	GivesWay.take(units)
	for o in units:
		var u: Unit = o as Unit
		if u == null:
			continue
		u._grid_angle_at_step = u.soldier_block_world_angle()
		if u._sim_soldier_pos.is_empty():   # no bodies out, a far block: it holds no ground (box)
			u._ground_box = Rect2()
			u._march_box = Rect2()
			continue
		var stands: bool = not goes_on(u) and not MarchingOff.about_to(u, units)
		u._ground_box = box(u) if stands else Rect2()
		u._march_box = box(u) if not stands and FriendsMarching.followed(u, units) else Rect2()


static func goes_on(u: Unit) -> bool:
	return u._approach_velocity.length() > SoldierBodies.REST_SPEED


## The box the men of `u` stand in, bodies and all, in the frame turned by its grid's angle: a field
## point p lies in it at p.rotated(-Unit._grid_angle_at_step). A man whose body does not touch the
## ground its places cover (as the bodies stepped for them this tick) is none of it. No man, no area.
## In a fight the foe can cut a block in two, and it closes up on one of the halves while the other
## still fights where it stands. So when more than `cut_off` of its men are off that ground, its ground
## is where the men are, without the `far_out` of them who stand farthest out on each side.
static func box(u: Unit, cut_off: float = 0.25, far_out: float = 0.05) -> Rect2:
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
	var all: PackedVector2Array = square * u._sim_soldier_pos
	for p in all:
		if touching.has_point(p):
			men.append(p)
	if n - men.size() > cut_off * n and u.is_engaged():
		return _most(all, floori(far_out * n)).grow(body)
	return Rect2() if men.is_empty() else _around(men).grow(body)


## The box around `points` without the `out` of them farthest out on each of its four sides.
static func _most(points: PackedVector2Array, out: int) -> Rect2:
	var xs := PackedFloat32Array()
	var ys := PackedFloat32Array()
	for p in points:
		xs.append(p.x)
		ys.append(p.y)
	xs.sort()
	ys.sort()
	var from := Vector2(xs[out], ys[out])
	return Rect2(from, Vector2(xs[-1 - out], ys[-1 - out]) - from)


static func _around(points: PackedVector2Array) -> Rect2:
	var out := Rect2(points[0], Vector2.ZERO)
	for p in points:
		out = out.expand(p)
	return out


## The friendly blocks standing as `unit` sees them: each stood at the last soldier tick (take). Not
## one whose ranks the guide himself stands in: there is no way round that, and his men can only go
## out through it. Nor one with no bodies out. A far block, which has none out itself, sees none. A
## guide whose order names a friend, to relieve or reinforce it (UnitRelief, UnitReinforce),
## sees only those who stand short of that friend's line (ShortOfHisLine), and goes up through it. He
## reads only his own order, and others only by their ground: a host on the march goes round a reserve
## that stands, halted or told to come up but not yet stepped off. Only a unit being relieved does not
## go round the one relieving it: it falls back through those men (UnitRelief). No source tells of
## this: it is the sim's own reading. `whatever_order` counts them all the same, for the room beside him.
static func standing(unit: Unit, whatever_order: bool = false) -> Array[Unit]:
	var out: Array[Unit] = []
	if not unit.is_inside_tree() or unit.tier == FormationTier.FAR:
		return out
	var friend: Unit = null if whatever_order else sent_to(unit)
	for node in unit.get_tree().get_nodes_in_group("units"):
		var f: Unit = node as Unit
		if f != null and f != unit and f.team == unit.team and f._ground_box.has_area() \
				and not f._ground_box.has_point(unit.position.rotated(-f._grid_angle_at_step)) \
				and (whatever_order or not UnitRelief.relieves(f, unit)) \
				and (friend == null or ShortOfHisLine.stands(unit, friend, f)):
			out.append(f)
	return out


## Whether each friend of Unit.march_seen still stood at the last soldier tick (take), whatever orders
## `unit` has had since: what its leader reads to know the ground its march ended by is unchanged.
static func still_stand(unit: Unit) -> bool:
	var left: Array = Array(unit.march_seen)
	for node in unit.get_tree().get_nodes_in_group("units"):
		var f: Unit = node as Unit
		if f != null and f._ground_box.has_area():
			left.erase(f.uid)
	return left.is_empty()


## The friend still on the field in whose ranks or place `unit`'s order ends (Order.target_uid), as a
## relief or a reinforcement does, or null. One sent to support a friend halts by him (ByHisWard).
static func sent_to(unit: Unit) -> Unit:
	if unit.current_order == null or unit.current_order.target_uid < 0 \
			or unit.current_order.type == Order.Type.SUPPORT:
		return null
	for node in unit.get_tree().get_nodes_in_group("units"):
		var f: Unit = node as Unit
		if f != null and f != unit and f.uid == unit.current_order.target_uid and f.team == unit.team:
			return f
	return null
