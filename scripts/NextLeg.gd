class_name NextLeg
## How a block takes up the next leg of a queued way.
##
## A leg whose mark lies behind the block is a new move to the rear, and goes by the drill such a move
## goes by when it is ordered afresh (UnitManeuver.drill_for): foot turn about man by man and march off,
## horse wheel round on the move where there is room for it and turn about otherwise, and a short step
## back is walked facing the old way. Any other leg is the same march going on: the block wheels
## gradually onto it as it walks, with no halt for a drill.
##
## Turning about to go back over one's own ground is Asclepiodotus's about-turn (Tactics 10.3). That a
## block does so at each mark of a longer way is the sim's own reading.


## Whether the leg after the one `u` is on leads back behind it, so that it must come to a stand on
## this one's mark before it can go there.
static func goes_back(u: Unit) -> bool:
	return UnitManeuver.is_rear_move(u.facing, _way_on(u))


## Whether it goes back far enough for the men to turn about: a short step back they walk as they stand.
static func needs_a_turn_about(u: Unit) -> bool:
	return goes_back(u) and not UnitManeuver.is_backstep(u.facing, _way_on(u))


## The way from the mark `u` is on its way to, to the next one. A spot given twice, the second within
## the guide's reach of the first, counts once. Zero with no march queued.
static func _way_on(u: Unit) -> Vector2:
	var way := Vector2.ZERO
	for k in range(1, u.orders.size()):
		if u.orders[k].type != Order.Type.MOVE:
			break
		way = u.orders[k].target_pos - u.move_target
		if way.length() > u.guide_reach():
			break
	return way


## Turn `u` about for `order`, the leg it has just come to. True when the turn is under way, and the
## march waits for it. False when the leg is a plain march from here, the short step back included.
static func turns_about(u: Unit, order: Order) -> bool:
	var way: Vector2 = order.target_pos - u.position
	if not UnitManeuver.is_rear_move(u.facing, way) or u.ordered_facing != Vector2.ZERO:
		return false
	match UnitManeuver.drill_for(u, way):
		UnitManeuver.Drill.BACK_STEP:
			u.ordered_facing = u.facing
			return false
		UnitManeuver.Drill.MOVING_WHEEL:
			var swing: float = UnitManeuver.moving_wheel_turn_angle(u.facing, way)
			return u.begin_moving_wheel(order, 1 if swing >= 0.0 else -1, swing)
		UnitManeuver.Drill.REAR_MOVE:
			if UnitManeuver.is_wheel_turn(u.facing, way):
				return u.begin_about_face_with_wheel(order, UnitManeuver.wheel_turn_dir(u.facing, way))
			order.reform = u.reform_before_move
			return u.begin_about_face(order)
	return false
