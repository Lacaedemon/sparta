class_name OrderBearer
extends RefCounted
## One rider on his way to one unit, held as plain data (a replay's snapshot copies it): "uid" the
## unit, "at" where he is, "wait" the seconds left before the men have the order, or -1 while he is
## still on the way. He goes to where the unit is, not to where the unit was.


static func make(uid: int, at: Vector2) -> Dictionary:
	return {"uid": uid, "at": at, "wait": -1.0}


## Take `bearer` on by `delta` seconds. True once the men of `unit`, whom it is for, have the order.
static func step(bearer: Dictionary, unit: Unit, rules: Dictionary, delta: float) -> bool:
	if float(bearer["wait"]) >= 0.0:
		bearer["at"] = unit.position   # with the officers, who go where their men go
		bearer["wait"] = maxf(0.0, float(bearer["wait"]) - delta)
		return bearer["wait"] == 0.0
	_ride(bearer, unit, rules, delta)
	return false


## How long the officers take to have every man told: down the chain, and then along the front from the
## commander in the middle, a shout at a time.
static func pass_down(unit: Unit, rules: Dictionary) -> float:
	var shouts: int = ceili(unit._formation_local_half_extents().x / float(rules["shout"]))
	return float(rules["pass_down_s"]) + float(rules["telling_s"]) * maxi(0, shouts - 1)


## A rider goes round what he cannot ride through, and slows on the ground that slows a unit.
static func _ride(bearer: Dictionary, unit: Unit, rules: Dictionary, delta: float) -> void:
	var at: Vector2 = bearer["at"]
	var pace: float = float(rules["rider_speed"])
	var mark: Vector2 = unit.position
	if PathField.active != null:
		pace *= PathField.active.speed_at(at)
		mark = PathField.active.next_step(at, unit.position, unit.soldier_body_radius())
	var left: float = gap_to(at, unit)
	if left <= pace * delta:
		bearer["wait"] = pass_down(unit, rules)
	else:
		bearer["at"] = at.move_toward(mark, pace * delta)


## The ground between `at` and the nearest edge of `unit`'s block, in world units.
static func gap_to(at: Vector2, unit: Unit) -> float:
	var between: Vector2 = unit.position - at
	return maxf(0.0, between.length() - FormationTier.support_reach(
			unit._formation_local_half_extents(), unit.soldier_block_world_angle(), between))
