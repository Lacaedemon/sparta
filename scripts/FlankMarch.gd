class_name FlankMarch
## A new move order given to a block that is marching by the flank.
##
## A block goes by the flank when each man has turned a quarter where he stood and the block walks off on
## the ground it held in line (UnitManeuver.Drill.LATERAL_PIVOT). Its files then run along the way it goes.
## Told to go elsewhere, the men do the same again: each turns where he stands to whichever of the block's
## four faces looks nearest the new mark, and steps off. If that is a flank, the block goes on by the flank
## and turns back to its old front once there; if it is the front or the rear, it goes off in line. No man
## leaves his place in file and rank for the order, so none has to walk to another.
##
## Asclepiodotus (Tactics 10) names the turns men make singly where they stand: to the spear or the shield
## side, and about. No source held here says which of them a block already on the march by the flank is
## given for a new mark: the nearest face is the sim's own reading.


## Whether `u` is on a march by the flank, its turn into it or out of it included.
static func goes(u: Unit) -> bool:
	var order: Order = u.current_order
	if order == null or order.type != Order.Type.MOVE or u.state == Unit.State.FIGHTING:
		return false
	return order.pivot_return_angle != 0.0 or (u.is_order_turning() and Unit.is_quarter_turn_off(u.grid_fold()))


## The way the block fronts in line: where its front rank looks when no man is turned.
static func front(u: Unit) -> Vector2:
	var looks: Vector2 = u.active_leaf().turn_start_facing if u.is_order_turning() else u.facing
	return looks.normalized().rotated(u.grid_fold())


## Quarter turns (0 to 3, clockwise on screen) from the block's front to its face nearest `move_vec`.
static func quarters_to(u: Unit, move_vec: Vector2) -> int:
	return posmod(roundi(front(u).angle_to(move_vec) / (PI * 0.5)), 4)


## Whether the block would go on by the flank to a mark `move_vec` away, not off in line.
static func stays_by_flank(u: Unit, move_vec: Vector2) -> bool:
	return quarters_to(u, move_vec) % 2 != 0


## Give `order`, a move `move_vec` long, to a block for which goes() holds. False when the men can't turn
## in place now: the order is then installed and nothing more is done.
static func give(u: Unit, order: Order, move_vec: Vector2) -> bool:
	var line_front: Vector2 = front(u)
	var quarters: int = quarters_to(u, move_vec)
	var by_flank: bool = quarters % 2 != 0
	var turning: bool = u.is_order_turning()
	var face: Vector2 = line_front.rotated(quarters * PI * 0.5)
	# Already walking with that face ahead: no man has anything to turn to.
	var walks_on: bool = not turning and absf(u.facing.angle_to(face)) < PI * 0.25
	u.set_current_order(order)
	if walks_on:
		var march := Order.new_move(order.target_pos)
		march.parent = order
		order.children = [march]
		order._active_child = 0
	else:
		u.stand_fold_on_men()
		u.has_move_target = false
		if not u.begin_pivot(order, u.facing.angle_to(face)):
			return false
	if by_flank:
		order.pivot_return_angle = face.angle_to(line_front)
	u.start_order_response(true)
	if walks_on:
		u.move_target = order.target_pos
		u.has_move_target = true
	return true
