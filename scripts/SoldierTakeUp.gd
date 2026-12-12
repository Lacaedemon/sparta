class_name SoldierTakeUp
extends RefCounted
## Which routed men a horse unit's riders ride down (SoldierPursuitStep), and when each looks round
## for one. A rider rides at a routed man only under an order that sends him after the rout: an
## attack on the routed unit (Order.Type.ATTACK on it), or a standing order to pursue (the CHASE or
## SWEEP_ROUTERS stance). On a march elsewhere, holding, or fighting with no such order, he keeps
## to his order. Whether horse rode a broken enemy down unordered the sources reached do not say,
## so it is a named variant (Unit.horse_pursuit, Mode); both readings are the sim's inference.

## ORDERED: the default; a rider pursues only under an order to. ON_SIGHT: any horse unit not on
## HOLD rides down the routed men its riders see.
enum Mode { ORDERED, ON_SIGHT }


## Each of `unit`'s first `n` riders whose look-round falls on this tick (his reaction time,
## Unit.rout_reaction_ticks, on a battle tick of his own) looks for a routed man he may ride at:
## Unit._sim_chase_dir holds his way, ZERO when he sees none. The array is empty while no rider
## rides, and is emptied when the last one stops.
static func look_round(unit: Unit, n: int) -> void:
	if not unit.is_cavalry or unit.state == Unit.State.ROUTING:
		if not unit._sim_chase_dir.is_empty():
			unit._sim_chase_dir = PackedVector2Array()
		if not unit._sim_riding_back.is_empty():
			unit._sim_riding_back = PackedByteArray()
		return
	var quarry: int = _quarry_uid(unit)
	var any: bool = _any_routed(unit)
	if quarry < 0 and not any and unit._sim_chase_dir.is_empty():
		return
	var t0: int = Time.get_ticks_usec()   # a rider's looks are routing work (SoldierFlight.work_usec)
	if not unit._sim_chase_dir.is_empty() and unit._sim_chase_dir.size() != n:
		unit._sim_chase_dir.resize(n)
	var frame: int = Engine.get_physics_frames()
	var period: int = unit.rout_reaction_ticks()
	var riding: bool = false
	for i in range(n):
		if (SoldierFlight.tick + i) % period == 0:
			var way: Vector2 = Vector2.ZERO
			if quarry >= 0 or any:
				way = _look(unit, i, frame, quarry, any)
			if way != Vector2.ZERO and unit._sim_chase_dir.is_empty():
				unit._sim_chase_dir.resize(n)
			if not unit._sim_chase_dir.is_empty():
				if way == Vector2.ZERO and unit._sim_chase_dir[i] != Vector2.ZERO:
					_rides_back(unit, i, n)
				unit._sim_chase_dir[i] = way
		riding = riding or (not unit._sim_chase_dir.is_empty() \
				and unit._sim_chase_dir[i] != Vector2.ZERO)
	if not riding:
		unit._sim_chase_dir = PackedVector2Array()
	SoldierFlight.work_usec += Time.get_ticks_usec() - t0


## Rider `i` of `unit`'s first `n` sees no runner left to ride at: he rides back to his place
## (Unit._sim_riding_back), out of the troop's formed riders until he stands in it again
## (SoldierPursuitStep.come_back).
static func _rides_back(unit: Unit, i: int, n: int) -> void:
	if unit._sim_riding_back.size() != n:
		unit._sim_riding_back.resize(n)
	unit._sim_riding_back[i] = 1


## The way rider `i` rides: at the nearest running man he sees (ManPerception's routed-only
## look), when `any` or when that man is of the unit his order attacks (uid `quarry`); ZERO when
## he sees none, or the nearest runner he sees is of another unit. Level with the runner he rides
## on the way he faces, so he is not read as having lost him.
## TODO(#2020): under an order he gives up his quarry's runners when another unit's is nearer.
static func _look(unit: Unit, i: int, frame: int, quarry: int, any: bool) -> Vector2:
	var seen: Dictionary = SoldierFlight.perceived(unit, i, frame, true)
	var foe: Unit = seen["nearest_unit"]
	if foe == null or not (any or foe.uid == quarry):
		return Vector2.ZERO
	var way: Vector2 = foe.seen_bodies()[seen["nearest_index"]] - unit._sim_soldier_pos[i]
	if way == Vector2.ZERO and i < unit._sim_soldier_facing.size():
		way = unit._sim_soldier_facing[i]
	return way.normalized()


## The uid of the unit `unit`'s order attacks (Order.Type.ATTACK), or -1: read off the order, not
## off the target the unit has taken up, which contact can change.
static func _quarry_uid(unit: Unit) -> int:
	var o: Order = unit.current_order
	return o.target_uid if o != null and o.type == Order.Type.ATTACK else -1


## Whether `unit` rides down any routed man its riders see: a standing order to pursue, or the
## ON_SIGHT variant off HOLD.
static func _any_routed(unit: Unit) -> bool:
	return unit.order_mode == Unit.ORDER_CHASE or unit.order_mode == Unit.ORDER_SWEEP_ROUTERS \
			or (unit.horse_pursuit == Mode.ON_SIGHT and unit.order_mode != Unit.ORDER_HOLD)
