class_name OrderBearer
extends RefCounted
## One man, call, flag or word on its way to one unit, held as plain data (a replay's snapshot copies
## it): "uid" the unit, "by" how it goes (OrderCarriage.Reading), "at" where it is, "via" the unit it
## is being handed to along the line (-1 none), "wait" the seconds left before the men have it, or -1
## while it is still on the way. It goes to where the unit is, not to where the unit was. "in", "stood"
## and "telling" are WordAlongLine.step's: the unit whose men have the word, where it stood last tick,
## and how long the man at its edge has been shouting it over. "on_foot" is a runner in a rider's place.


static func make(uid: int, by: int, at: Vector2) -> Dictionary:
	return {"uid": uid, "by": by, "at": at, "via": -1, "wait": -1.0,
			"in": -1, "stood": at, "telling": 0.0, "on_foot": false}


## Take `bearer` on by `delta` seconds. True once the men of `unit`, whom it is for, have the order.
static func step(bearer: Dictionary, unit: Unit, own: Array, rules: Dictionary, delta: float) -> bool:
	if float(bearer["wait"]) >= 0.0:
		bearer["at"] = unit.position   # with the officers, who go where their men go
		bearer["wait"] = maxf(0.0, float(bearer["wait"]) - delta)
		return bearer["wait"] == 0.0
	if int(bearer["by"]) == OrderCarriage.Reading.WORD_ALONG_LINE:
		WordAlongLine.step(bearer, unit, own, rules, delta)
	else:
		_ride(bearer, unit, rules, delta)
	return false


## How long the officers take to have every man told: down the chain, and then along the front from the
## commander in the middle, a shout at a time.
static func pass_down(unit: Unit, rules: Dictionary) -> float:
	var shouts: int = ceili(unit._formation_local_half_extents().x / float(rules["shout"]))
	return float(rules["pass_down_s"]) + float(rules["telling_s"]) * maxi(0, shouts - 1)


static func _ride(bearer: Dictionary, unit: Unit, rules: Dictionary, delta: float) -> void:
	var at: Vector2 = bearer["at"]
	var on_foot: bool = bearer["on_foot"]
	var way: Array = _way(at, unit.position, float(rules["runner_speed" if on_foot else "rider_speed"]),
			unit.soldier_body_radius(), on_foot)
	if gap_to(at, unit) <= float(way[1]) * delta:
		bearer["wait"] = pass_down(unit, rules)
	else:
		bearer["at"] = at.move_toward(way[0], float(way[1]) * delta)


## Where a man riding from `at` to `goal` at `pace` is after `delta` seconds, keeping `clear` of what he
## cannot ride through, and slowed by the ground and the water he is on.
static func ride(at: Vector2, goal: Vector2, pace: float, clear: float, delta: float) -> Vector2:
	var way: Array = _way(at, goal, pace, clear, false)
	return at.move_toward(way[0], float(way[1]) * delta)


## The point a messenger at `at` makes for next on his way to `goal`, and how fast he goes there, out of
## `pace`: he goes round what stops a man on foot or on a horse, whichever he is, and the ground and any
## water slow him.
static func _way(at: Vector2, goal: Vector2, pace: float, clear: float, on_foot: bool) -> Array:
	var ground: PathField = PathField.active if on_foot or PathField.active_mounted == null else PathField.active_mounted
	var mark: Vector2 = goal
	if ground != null:
		pace *= ground.speed_at(at)
		mark = ground.next_step(at, goal, clear)
	return [mark, pace * WaterUnderfoot.pace_at(WaterUnderfoot.messenger(on_foot), at, at.direction_to(mark), pace)]


static func _found(own: Array, uid: int) -> Unit:
	for u: Unit in own:
		if u.uid == uid:
			return u
	return null


## Where in `unit`'s block the man nearest to `goal` stands. `half` is the block's half extents, for a
## caller who has them by him.
static func edge_toward(unit: Unit, goal: Vector2, half: Vector2 = unit._formation_local_half_extents()) -> Vector2:
	var turned: float = unit.soldier_block_world_angle()
	return unit.position + (goal - unit.position).rotated(-turned).clamp(-half, half).rotated(turned)


## The ground between `at` and the man of `unit` nearest to it, in world units.
static func gap_to(at: Vector2, unit: Unit) -> float:
	return at.distance_to(edge_toward(unit, at))
