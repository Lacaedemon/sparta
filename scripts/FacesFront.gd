class_name FacesFront
extends RefCounted
## How a block of foot told to keep its ground (Hold, or Brace) faces its own front again. A foe who
## comes on its flank or its rear is met by each man turning to him where he stands. Once he is gone the
## officer gives the word and each man turns back, again where he stands, so the ranks end as they were
## drawn up. The drill is the "eis orthon apodounai" of the Greek manuals, to face to the front again
## (Asclepiodotus 10.1). The manuals do not say when the officer gives it: that he waits some seconds,
## and what foe stays his word, are the sim's own modelling.

## Nearer to its front than this, in radians, the block is on it.
const ON_IT: float = 0.001


## Whether `unit` is a block that keeps its ground, and so has a front of its own to come back to. No
## rider turns his mount about on the spot in the ranks, and a square has no one front.
static func keeps_one(unit: Unit) -> bool:
	return not unit.is_cavalry and not unit.in_square() and not unit.has_move_target \
			and (unit.order_mode == Unit.ORDER_HOLD or unit.order_mode == Unit.ORDER_BRACE)


## As the men of `unit` turn to a foe: the front they stood on until now is the one they come back to.
static func note(unit: Unit) -> void:
	unit._front_wait = 0.0
	if not keeps_one(unit):
		forget(unit)
	elif unit._own_front == Vector2.ZERO:
		unit._own_front = unit.facing


## `unit` has a new order, or runs: the front it stood on is no longer its own.
static func forget(unit: Unit) -> void:
	unit._own_front = Vector2.ZERO
	unit._front_wait = 0.0


## One tick of `unit` standing with nobody to fight. Counts the officer's wait and then turns the men to
## their front; true while they turn. A foe who comes to blows meanwhile takes the turn over.
static func turns_back(unit: Unit, delta: float) -> bool:
	if unit._own_front == Vector2.ZERO:
		return false
	if not keeps_one(unit) or absf(unit.facing.angle_to(unit._own_front)) <= ON_IT:
		forget(unit)
		return false
	if unit._engage_turn_target != unit._own_front:
		if unit._in_enemy_contact or stayed(unit, unit.get_tree().get_nodes_in_group("units")):
			unit._front_wait = 0.0
			return false
		unit._front_wait += delta
		if unit._front_wait < unit.front_again_after:
			return false
		unit._fold_engage_turn_in_progress()
		unit._engage_turn_start_facing = unit.facing
		unit._engage_turn_target = unit._own_front
	if unit._advance_turn(unit._own_front, delta):
		unit._settle_engage_turn()
		unit._count_fold_to_square()   # what the grid turned in the fight, it turns back
		forget(unit)
		return false
	return true


## Whether a foe among `all_units` stays the officer's word: one the men face better as they stand now
## than from their own front, in sight, and near enough to be on them within the officer's wait.
static func stayed(unit: Unit, all_units: Array) -> bool:
	for foe: Unit in all_units:
		if foe.team == unit.team or foe.state == Unit.State.DEAD or foe.state == Unit.State.ROUTING:
			continue
		var to_him: Vector2 = foe.position - unit.position
		if absf(unit.facing.angle_to(to_him)) < absf(unit._own_front.angle_to(to_him)) \
				and WordAlongLine.gap_between(unit, foe) <= SquareInTime.ground_covered(
						foe._approach_velocity.length(), foe.accel, foe.move_speed, unit.front_again_after) \
				and unit._enemy_is_perceived(foe):
			return true
	return false
