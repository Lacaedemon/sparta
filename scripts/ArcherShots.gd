class_name ArcherShots
extends RefCounted
## How many arrows of one volley find their mark: each living archer looses his own arrow, if a
## foe stands within his own reach, and each arrow has its own chance. So a thinned block shoots
## in proportion to the men it has left, and the men of a deep or wide block whom the foe is out
## of reach of loose nothing. Where the arrows come down is ProjectileField's business.


## The arrows that find their mark when `shooter`'s men loose at `target`. `volley_hits` is what
## Unit.missile_volley_men men would land on average at point blank; every archer has an equal
## share of it, blunted by the distance to the foe nearest him (Unit.missile_accuracy). One draw
## from `rng` for each archer with a foe in reach, in the order the men stand in the unit.
static func hits(shooter: Unit, target: Unit, volley_hits: float,
		rng: RandomNumberGenerator) -> int:
	var share: float = volley_hits / float(maxi(1, shooter.missile_volley_men))
	var found: int = 0
	for dist in distances(shooter, target):
		if rng.randf() < share * shooter.missile_accuracy(dist):
			found += 1
	return found


## How far off the foe nearest each living archer is, for the archers with one in reach. Where a
## side has no men to read, every archer is as far off as the two units are, and the caller has
## already found the foe in reach.
static func distances(shooter: Unit, target: Unit) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	if shooter._sim_soldier_pos.is_empty() or target._sim_soldier_pos.is_empty():
		out.resize(maxi(0, shooter.soldiers))
		out.fill(shooter.position.distance_to(target.position))
		return out
	# With no loss of aim over distance any foe in reach will do, so the search stops at the first.
	var first_will_do: bool = shooter.missile_accuracy_at_max == 1.0
	var reach_sq: float = shooter.missile_range * shooter.missile_range
	for i in range(shooter._sim_soldier_pos.size()):
		if not ManReach.alive(shooter, i):
			continue
		var at: Vector2 = shooter._sim_soldier_pos[i]
		var best_sq: float = INF
		for k in range(target._sim_soldier_pos.size()):
			if not ManReach.alive(target, k):
				continue
			best_sq = minf(best_sq, at.distance_squared_to(target._sim_soldier_pos[k]))
			if first_will_do and best_sq <= reach_sq:
				break
		if best_sq <= reach_sq:
			out.append(sqrt(best_sq))
	return out
