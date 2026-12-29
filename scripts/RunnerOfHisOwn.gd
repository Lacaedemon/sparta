class_name RunnerOfHisOwn
extends RefCounted
## Which running man a rider makes for once he sees that comrades are on the nearest one already
## (SoldierTakeUp). A comrade before him who rides at that runner has him, and one man behind the
## other they would only ride in a file, where the first alone can strike. So he looks for the
## nearest runner he sees at whom fewer comrades ride than one runner takes (Unit.riders_a_runner);
## with none to be had he makes for the nearest, as before. He goes by what he sees of his comrades:
## how near each is to the runner, and which way he rides. No source found says how riders shared
## out the men they rode down, so this is the sim's inference.


## Where the man rider `i` of `unit` makes for stands: `nearest`, the nearest runner he sees, or
## the nearest one free of comrades. A comrade rides at a runner if his way passes within `half` of
## him. Only the men of the unit with uid `only_uid` count, -1 for any.
static func pick(unit: Unit, i: int, nearest: Vector2, half: float, only_uid: int) -> Vector2:
	if unit.riders_a_runner <= 0 or not taken(unit, i, nearest, half):
		return nearest
	var pos: Vector2 = unit._sim_soldier_pos[i]
	var sight: RefCounted = RouterSight.perception()
	var near: Dictionary = sight.sight_near(unit, i)
	var best: Vector2 = nearest
	var best_sq: float = sight.sight_of(unit) * sight.sight_of(unit)
	for foe in SoldierCornered.foes_near(unit, pos, sight.sight_of(unit)):
		# TODO(#1996): a man is a runner by what he does, not by his regiment's state.
		if foe.state != Unit.State.ROUTING or (only_uid >= 0 and foe.uid != only_uid):
			continue
		for body in foe.seen_bodies():
			var d_sq: float = pos.distance_squared_to(body)
			if d_sq < best_sq and not taken(unit, i, body, half) \
					and (near.is_empty() or sight.sees_from(near, unit, i, body)):
				best = body
				best_sq = d_sq
	return best


## Whether as many comrades of rider `i` as one runner takes ride at the runner at `body` already:
## each nearer to him than rider `i`, on a way that passes within `half` of him.
static func taken(unit: Unit, i: int, body: Vector2, half: float) -> bool:
	var own_sq: float = unit._sim_soldier_pos[i].distance_squared_to(body)
	var on_him: int = 0
	for j in range(mini(unit._sim_chase_dir.size(), unit._sim_soldier_pos.size())):
		var way: Vector2 = unit._sim_chase_dir[j]
		if j == i or way == Vector2.ZERO:
			continue
		var to: Vector2 = body - unit._sim_soldier_pos[j]
		if to.length_squared() < own_sq and to.dot(way) > 0.0 and absf(to.cross(way)) <= half:
			on_him += 1
			if on_him >= unit.riders_a_runner:
				return true
	return false
