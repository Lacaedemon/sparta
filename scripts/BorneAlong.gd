class_name BorneAlong
## A man on foot whom a foe's horse bears along before it, faster than he can walk, gets out of its
## way: he steps aside, to the side of its path he is already nearer to, until its body has gone by.
## He does so whether or not the fight has him down as one who strikes, and whether or not the rider
## is fighting or riding clear. A man the horse has not moved stands to it as he did: only one who has
## lost his footing already looks to get clear. No source we hold tells of a single man here; that a
## man will not run on before a horse he can step away from is the sim's reading.

## How far beyond the two bodies' touch, as a share of it, a horse still counts as against a man: the
## push-back leaves two bodies it has parted just touching, so a strict touch would come and go.
const TOUCH_SLACK: float = 0.05


## Turns the steps of every man a foe's horse bears along aside from it. Battle runs it once a tick,
## after the passes that lay each man's steering bias down (Unit._sim_steer) and before the bodies step.
static func mark(units: Array, slack: float = TOUCH_SLACK) -> void:
	var horse: Array[Unit] = []
	for o in units:
		var u: Unit = o as Unit
		if u != null and u.is_cavalry and _stands(u):
			horse.append(u)
	if horse.is_empty():
		return
	for o in units:
		var u: Unit = o as Unit
		if u != null and not u.is_cavalry and _stands(u) and u.state != Unit.State.ROUTING:
			for h in horse:
				if h.team != u.team:
					_turn_aside(u, h, slack)


## Whether `u` has bodies for the pass to read.
static func _stands(u: Unit) -> bool:
	return u.state != Unit.State.DEAD and u.tier != FormationTier.FAR \
			and u._sim_steer.size() == u._sim_soldier_pos.size() \
			and u._sim_body_vel.size() == u._sim_soldier_pos.size()


static func _turn_aside(u: Unit, h: Unit, slack: float) -> void:
	var touch: float = (u.soldier_body_radius() + h.soldier_body_radius()) * (1.0 + slack)
	var walk_sq: float = u.walk_speed * u.walk_speed
	var riding := PackedInt32Array()   # the riders quick enough to bear a man along
	for j in range(h._sim_body_vel.size()):
		if h._sim_body_vel[j].length_squared() > walk_sq:
			riding.append(j)
	if riding.is_empty():
		return
	for i in range(u._sim_body_vel.size()):
		if u._sim_body_vel[i].length_squared() <= walk_sq:
			continue
		for j in riding:
			if u._sim_soldier_pos[i].distance_squared_to(h._sim_soldier_pos[j]) > touch * touch:
				continue
			var step: Vector2 = aside(u._sim_soldier_pos[i], u._sim_body_vel[i], h._sim_soldier_pos[j],
					h._sim_body_vel[j], u.walk_speed, u.jog_speed)
			if step != Vector2.ZERO:
				u._sim_steer[i] = step   # he looks to nothing else until he is clear
				break


## How a man at `here`, moving at `vel`, walks to get clear of a horse at `horse` that moves at
## `horse_vel` and touches him: across its path at `pace`, or zero when it does not bear him along.
## It does when both go the horse's way faster than `walk`, the man before it.
static func aside(here: Vector2, vel: Vector2, horse: Vector2, horse_vel: Vector2, walk: float,
		pace: float) -> Vector2:
	if horse_vel.length_squared() <= walk * walk:
		return Vector2.ZERO
	var way: Vector2 = horse_vel.normalized()
	var off: Vector2 = here - horse
	if off.dot(way) <= 0.0 or vel.dot(way) <= walk:
		return Vector2.ZERO
	var right: Vector2 = way.orthogonal()
	return right * (pace if off.dot(right) >= 0.0 else -pace)
