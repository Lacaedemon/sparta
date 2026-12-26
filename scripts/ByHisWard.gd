class_name ByHisWard
extends RefCounted
## How a unit told to support a friend keeps by him while no foe comes near (Unit._support_tick). Its
## guide leads it the shortest way round the friends who stand across its way, as on any march
## (MarchRoundFriends), and halts it where it comes up on the friend it guards: bodies are solid, and
## men who press in among his ranks can neither guard him nor get out again. Behind him on the march it
## keeps the pace that lets it pull up short of his rear (KeepBehind). Where one of the two is so far from
## any foe that the sim keeps no men for it (FormationTier.FAR), the ground its places cover stands for them.
##
## No source read so far says how near one block stood to another it was to support: the distance
## (Unit.SUPPORT_FOLLOW_DISTANCE) is the sim's own choice, and so is halting as soon as either that is
## reached or the two blocks would touch.


## How near the place where it halts its guide comes before it stands, as at the end of a march.
const ARRIVED: float = 5.0   # tuned in wu, as in Unit._think


## Lead `unit` one tick on toward the friend it guards, or let it stand by him.
static func keep(unit: Unit, delta: float) -> void:
	var ward: Unit = unit.support_target
	var near: float = Unit.SUPPORT_FOLLOW_DISTANCE
	if unit.position.distance_squared_to(ward.position) <= near * near \
			or _far(unit) and not FriendsGround.goes_on(ward) and _room(unit) <= ARRIVED:
		unit.state = Unit.State.IDLE
		return
	var way: PackedVector2Array = MarchRoundFriends.way(unit, ward.position, true, false)
	if unit.position.distance_squared_to(way[0]) <= ARRIVED * ARRIVED or _waits(unit, way):
		unit.state = Unit.State.IDLE
		return
	unit._move_to(way[0], delta, false, true, way[0] != ward.position, way[1])


## Whether `unit`, halted, stands till the friend it guards has gone on: with no room yet to step off
## after him, it does not turn after him either, for its corner would swing in among his men.
static func _waits(unit: Unit, way: PackedVector2Array) -> bool:
	return unit._current_speed <= SoldierBodies.REST_SPEED and unit.support_target._march_box.has_area() \
			and KeepBehind.pace(unit, way[1] if way[1].is_finite() else way[0],
					unit._formation_local_half_extents(), unit.walk_speed) <= SoldierBodies.REST_SPEED


## The pace `unit` keeps on its way to `to`, at most `pace_wanted`, with the block's half-extents
## `extents`: under any order but to support a friend, or closing on `foe`, the pace it wanted.
static func pace(unit: Unit, foe: Unit, to: Vector2, extents: Vector2, pace_wanted: float) -> float:
	if foe != null or not guards(unit):
		return pace_wanted
	if not _far(unit):
		return KeepBehind.pace(unit, to, extents, pace_wanted)
	var theirs: float = unit.support_target._approach_velocity.dot(unit.position.direction_to(to))
	return clampf(theirs + sqrt(2.0 * maxf(0.0, unit.arrival_brake_rate() * _room(unit))), 0.0, pace_wanted)


static func _far(unit: Unit) -> bool:
	return unit.tier == FormationTier.FAR or unit.support_target.tier == FormationTier.FAR


## The room between `unit` and the friend it guards, along the line between the two.
static func _room(unit: Unit) -> float:
	var ward: Unit = unit.support_target
	return PassThrough.room_ahead(unit, ward, ward.position.direction_to(unit.position))


static func guards(unit: Unit) -> bool:
	return unit.order_mode == Unit.ORDER_SUPPORT and unit.support_target != null
