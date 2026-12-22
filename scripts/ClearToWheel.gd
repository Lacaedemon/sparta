class_name ClearToWheel
extends RefCounted
## Whether a troop's leader has the ground to wheel over: a wheel carries the whole block round its hinge
## like a door, and riders who meet a standing friend on the way are stopped among his men. A leader who
## sees friends stand there does not begin it, and the troop goes by the route foot takes. No source held
## here says when a leader held off a wheel: this is the sim's own reading.

## How far the block swings between two looks at the ground under it.
const LOOK_EVERY := deg_to_rad(5.0)


## Whether no friend stands on the ground `unit` covers in a wheel through `angle` about `hinge`, which
## rides on at `pace` as the wheel turns at `rate` (UnitManeuver.moving_wheel_end_centre). A friend whose
## ground it covers already as it stands is not counted: the wheel does not bring it there.
static func clear(unit: Unit, hinge: Vector2, angle: float, pace: float, rate: float,
		look_every: float = LOOK_EVERY) -> bool:
	var friends: Array[Unit] = FriendsGround.standing(unit, true)
	if friends.is_empty() or rate <= 0.0:
		return true
	var half: Vector2 = unit._formation_local_half_extents() + Vector2.ONE * unit.soldier_body_radius()
	var ranks: float = unit.soldier_block_world_angle()
	var looks: int = maxi(1, ceili(absf(angle) / look_every))
	for f in friends:
		var held := PathField.new(Rect2())
		held.block_rect(f._ground_box)
		var turned: float = -f._grid_angle_at_step
		if held.footprint_blocked(unit.position.rotated(turned), Vector2.from_angle(ranks + turned), half):
			continue
		for k in range(1, looks + 1):
			var swung: float = angle * k / looks
			var at: Vector2 = UnitManeuver.moving_wheel_end_centre(unit.position, unit.facing, hinge, swung,
					pace, rate)
			if held.footprint_blocked(at.rotated(turned), Vector2.from_angle(ranks + swung + turned), half):
				return false
	return true
