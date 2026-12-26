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
	var riding: Array[PackedInt32Array] = []   # each troop's riders quick enough to bear a man along
	var ground: Array[Rect2] = []              # and the ground they are on
	for o in units:
		var u: Unit = o as Unit
		if u != null and u.is_cavalry and _stands(u):
			horse.append(u)
			riding.append(_quicker(u, 0.0))
			ground.append(_ground(u, riding[-1]))
	if horse.is_empty():
		return
	for o in units:
		var u: Unit = o as Unit
		if u == null or u.is_cavalry or not _stands(u) or u.state == Unit.State.ROUTING:
			continue
		var moving: PackedInt32Array = _quicker(u, u.walk_speed)
		if moving.is_empty():
			continue
		var place: Rect2 = _ground(u, moving)
		for k in range(horse.size()):
			var h: Unit = horse[k]
			var touch: float = (u.soldier_body_radius() + h.soldier_body_radius()) * (1.0 + slack)
			if h.team != u.team and not riding[k].is_empty() \
					and place.grow(touch).intersects(ground[k], true):
				_turn_aside(u, moving, h, riding[k], ground[k].grow(touch), touch)


## The men of `u` who move faster than `pace`.
static func _quicker(u: Unit, pace: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	for i in range(u._sim_body_vel.size()):
		if u._sim_body_vel[i].length_squared() > pace * pace:
			out.append(i)
	return out


## The smallest box round the men `who` of `u`.
static func _ground(u: Unit, who: PackedInt32Array) -> Rect2:
	if who.is_empty():
		return Rect2()
	var box := Rect2(u._sim_soldier_pos[who[0]], Vector2.ZERO)
	for i in who:
		box = box.expand(u._sim_soldier_pos[i])
	return box


## Whether `u` has bodies for the pass to read.
static func _stands(u: Unit) -> bool:
	return u.state != Unit.State.DEAD and u.tier != FormationTier.FAR \
			and u._sim_steer.size() == u._sim_soldier_pos.size() \
			and u._sim_body_vel.size() == u._sim_soldier_pos.size()


static func _turn_aside(u: Unit, moving: PackedInt32Array, h: Unit, riding: PackedInt32Array,
		near: Rect2, touch: float) -> void:
	for i in moving:
		if not near.has_point(u._sim_soldier_pos[i]):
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
