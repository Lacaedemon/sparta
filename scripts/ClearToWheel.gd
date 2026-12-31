class_name ClearToWheel
extends RefCounted
## Whether a troop's leader has the ground to wheel over: a wheel carries the whole block round its hinge
## like a door, and riders who meet a standing friend on the way are stopped among his men. A leader who
## sees friends stand there does not begin it, and the troop goes by the route foot takes. Friends sent
## off by the same order still stand there when he looks, and horse is round before foot has left. No
## source held here says when a leader held off a wheel: this is the sim's own reading.

## How far the block swings between two looks at the ground under it.
const LOOK_EVERY := deg_to_rad(5.0)


## Whether no friend stands on the ground `unit` covers in a wheel through `angle` about `hinge`, which
## rides on at `pace` as the wheel turns at `rate` (UnitManeuver.moving_wheel_end_centre). Of a friend's
## ground it covers already as it stands, the wheel may take it off, but not farther on.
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
		var covers: float = held.footprint_overlap_area(unit.position.rotated(turned),
				Vector2.from_angle(ranks + turned), half)
		for k in range(1, looks + 1):
			var swung: float = angle * k / looks
			var at: Vector2 = UnitManeuver.moving_wheel_end_centre(unit.position, unit.facing, hinge, swung,
					pace, rate)
			if held.footprint_overlap_area(at.rotated(turned), Vector2.from_angle(ranks + swung + turned),
					half) > covers + OrderFootprint.AREA_SLACK:
				return false
	return true


## Where the men of each wheeling unit are bound this tick, before other bodies stop any of them
## (PushBackUnits.resolve).
static func bound(units: Array) -> Dictionary[Unit, PackedVector2Array]:
	var out: Dictionary[Unit, PackedVector2Array] = {}
	for o in units:
		var u: Unit = o as Unit
		if u != null and u.is_wheeling():
			out[u] = u._sim_soldier_pos.duplicate()
	return out


## Add what the men of each wheel lost of this tick's way by being stopped, on the whole, to its order:
## what comrades take from each other in the ranks cancels out, and what others take does not. Read
## man by man against `bound_for`, so before any of them is laid out (PushBackUnits.resolve).
static func lost(bound_for: Dictionary[Unit, PackedVector2Array]) -> void:
	for u in bound_for:
		var short := Vector2.ZERO
		for i in range(bound_for[u].size()):
			short += bound_for[u][i] - u._sim_soldier_pos[i]
		u.active_leaf().wheel_lost += short / maxi(bound_for[u].size(), 1)


## Whether the men of a wheeling `unit` are held back by whoever stands in its swing: on the whole they
## have lost more than Unit.wheel_held_lag to them (lost). Men dress on their leader and he does not
## leave them, so the wheel ends there, on the front it has come to. This too is the sim's own reading.
static func held(unit: Unit) -> bool:
	return unit.active_leaf().wheel_lost.length() > unit.wheel_held_lag
