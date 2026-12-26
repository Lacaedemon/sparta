class_name SquareInTime
extends RefCounted
## When a leader of foot calls for the square against horse: while his men can still finish it before
## the first rider is among them. He goes by the ground between the edges of the two blocks, the
## riders nearest him and not the middle of the squadron, so a wide line of horse and a deep column
## that start equally far off bring the word at the same moment.

## How long his men take to stand in square, in seconds, once he gives the word. Measured on 48, 100
## and 140 spearmen drawn up in close order: nine in ten stand within a quarter of a metre of where
## they end after 5, 2.7 and 2.7 s, and half of them after 2.7, 1.8 and 1.8 s.
const FORM_SECONDS: float = 3.0


## Whether horse `foe` give the leader of `u` reason to square up now: they come on at his men and
## could be there within `seconds`. Horse that stand, or ride elsewhere, do not, however near: his men
## can go on marching at them, which they could not in a square.
static func calls_for_it(u: Unit, foe: Unit, seconds: float = FORM_SECONDS) -> bool:
	return comes_at(u, foe) and WordAlongLine.gap_between(u, foe) <= ground_covered(
			foe._approach_velocity.length(), foe.accel, foe.move_speed, seconds)


## Whether the leader of `u` may open the square he called for himself: no horse of the foe among
## `all_units` could be at his men before they had opened out and squared up once more, `seconds` for
## each. Any horse near enough to do it keeps him in square, whichever way they face now, save those
## broken or at blows with somebody else. A square he was ordered into is not his to open.
static func may_open(u: Unit, all_units: Array, seconds: float = FORM_SECONDS) -> bool:
	if u.squared_up_from == Unit.NOT_HIS_SQUARE or not u.in_square() or u._in_enemy_contact:
		return false
	for foe: Unit in all_units:
		if foe.team == u.team or not foe.is_cavalry or foe._in_enemy_contact \
				or foe.state == Unit.State.DEAD or foe.state == Unit.State.ROUTING:
			continue
		if WordAlongLine.gap_between(u, foe) <= ground_covered(
				foe._approach_velocity.length(), foe.accel, foe.move_speed, 2.0 * seconds):
			return false
	return true


## Whether `foe` ride at `u`: the lane their block sweeps on its present course crosses his.
static func comes_at(u: Unit, foe: Unit) -> bool:
	if foe._approach_velocity == Vector2.ZERO:
		return false
	var way: Vector2 = foe._approach_velocity.normalized()
	var to_him: Vector2 = u.position - foe.position
	var side: Vector2 = way.orthogonal()
	return to_him.dot(way) > 0.0 \
			and absf(to_him.dot(side)) <= _reach(u, side) + _reach(foe, side)


## The ground a rider going at `speed` covers in `seconds` if he puts his horse to its best pace now:
## he gathers pace at `accel` up to `top` and holds it.
static func ground_covered(speed: float, accel: float, top: float, seconds: float) -> float:
	if accel <= 0.0 or speed >= top:
		return speed * seconds
	var gathering: float = minf(seconds, (top - speed) / accel)
	return speed * gathering + 0.5 * accel * gathering * gathering + top * (seconds - gathering)


static func _reach(unit: Unit, toward: Vector2) -> float:
	return FormationTier.support_reach(unit._formation_local_half_extents(),
			unit.soldier_block_world_angle(), toward)
