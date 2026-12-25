class_name GeneralPost
extends RefCounted
## Where each side's general stands, which is where his orders set out from: with the unit he rides
## with (Unit.is_general, which no army sets yet) while the battle has one, else behind the middle of his
## army as it deployed.
## If his unit falls he stays where it fell; who takes over from a fallen general is not modelled.


## Where team `team`'s general stands as the battle opens, `back` world units behind his rearmost men.
static func at_deployment(units: Array, back: float, field: Rect2) -> Vector2:
	if units.is_empty():
		return field.get_center()
	var centre := Vector2.ZERO
	var front := Vector2.ZERO
	for u: Unit in units:
		centre += u.position / units.size()
		front += u.facing
	front = front.normalized()
	var rear: float = 0.0
	for u: Unit in units:
		rear = maxf(rear, (centre - u.position).dot(front) + FormationTier.support_reach(
				u._formation_local_half_extents(), u.soldier_block_world_angle(), front))
	return (centre - front * (rear + back)).clamp(field.position, field.end)


## His post now: his unit's place while it stands, else `last`.
static func now(units: Array, last: Vector2) -> Vector2:
	for u: Unit in units:
		if u.is_general:
			return u.position
	return last
