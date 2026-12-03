class_name SoldierFlightWay
extends RefCounted
## The way a routed man chooses for himself when he looks round (SoldierFlightStep): from the
## foes he perceives and the refuge he knows (SoldierFlight.refuge_direction). It never comes
## to nothing: a panicking man does not stand still in front of the enemy where his refuge's
## pull and the enemy's push happen to balance. With the enemy between him and his refuge he
## runs away from them and round them, on a side he chooses afresh each time he looks round, and
## between looks keeps the way he chose (SoldierFlightStep).


## His own direction, which never stalls. With the foes he perceives between him and his refuge
## (the refuge within a quarter-turn of the `threat`), he runs round them on one side: the side his
## refuge lies to of them, or, with the refuge straight behind them, his own side (own_side); and
## if `grown` rock shuts that side within his reach while the other is open, the other. He runs
## away from them as strongly as he feels them (the
## threat's weight, up to 1), so a man who barely sees them at the edge of his sight runs along
## them rather than turning back out of sight, where his refuge would turn him in again.
## Otherwise his refuge's pull (rout_refuge_weight) and the threat's push add, both pointing
## away from the foes.
static func choose(unit: Unit, i: int, threat: Vector2,
		grown: Array[Rect2] = []) -> Vector2:
	var pos: Vector2 = unit._sim_soldier_pos[i]
	var refuge: Vector2 = SoldierFlight.refuge_direction(unit, pos)
	if threat.length_squared() <= 0.000001:
		return refuge
	var away: Vector2 = -threat.normalized()
	if refuge.dot(away) >= 0.0:
		return (refuge * unit.rout_refuge_weight - threat).normalized()
	var side: Vector2 = refuge - away * refuge.dot(away)
	if side.length_squared() <= 0.000001:
		side = away.orthogonal() * own_side(unit, i, away.orthogonal())
	side = side.normalized()
	var stride: float = unit.soldier_reach()
	if SoldierLookRound.rock_between(pos, pos + side * stride, grown) \
			and not SoldierLookRound.rock_between(pos, pos - side * stride, grown):
		side = -side
	return (side + away * minf(1.0, threat.length())).normalized()


## Which way along `across` (+1 or -1) man `i` of `unit` turns when nothing else chooses for him:
## away from the bulk of the men of his own unit he can see (ManPerception.sees: within his
## sight and his line of sight), so a block's files part to either side, else the way he is
## already moving, else along `across`. He goes by the men he sees, not by where his unit's
## centre lies.
static func own_side(unit: Unit, i: int, across: Vector2) -> float:
	var pos: Vector2 = unit._sim_soldier_pos[i]
	var frame: int = Engine.get_physics_frames()
	var perceive: bool = SoldierFlight.perceive_threats and frame == SoldierFlight._frame
	# His sight rule is read once (ManPerception.sight_near), and a mate past the farthest he can
	# see is passed over before any sightline is traced to him.
	var seer: RefCounted = RouterSight.perception()
	var near: Dictionary = seer.sight_near(unit, i) if perceive else {}
	var reach: float = unit.sight_range
	if perceive:
		reach = seer.sight_of(unit)
		for f in near.get("factors", PackedFloat64Array()):
			reach = maxf(reach, seer.sight_of(unit) * f)
	var reach_sq: float = reach * reach
	var lean: float = 0.0
	for j in range(unit._sim_soldier_pos.size()):
		var q: Vector2 = unit._sim_soldier_pos[j]
		if j == i or pos.distance_squared_to(q) > reach_sq:
			continue
		if not perceive or seer.sees_from(near, unit, i, q):
			lean -= (q - pos).dot(across)
	if absf(lean) <= 0.000001 and i < unit._sim_body_vel.size():
		lean = unit._sim_body_vel[i].dot(across)
	return -1.0 if lean < 0.0 else 1.0
