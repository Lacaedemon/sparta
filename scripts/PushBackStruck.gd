class_name PushBackStruck
extends RefCounted
## SoldierPushBack's struck runner: a running man an enemy runs into is hurt by the blow, and may be
## knocked down by it, by the rule ManContact (SoldierEnemyContact) uses for the men it files, and is
## never carried along faster than a blow may drive a man.

const Crowd = preload("res://scripts/PushBackCrowd.gd")


## Running man `m` of `c` is struck by enemy `o`, `n` the unit line from `j` toward `i` of the pair
## (`m` and `o` are `i` and `j` in some order), `vi` and `vj` their speeds along `n` before the
## blow, `mi` and `mj` their masses, `together` the speed along `n` the blow would carry the pair
## at, and `held` the momentum along `n` the legs and the edge of the ground of the man carried
## took out of the pair first. He is struck whichever of the two the blow carries.
## The blow carries him no faster than a blow drives a man (SoldierCombat.capped_knockback_velocity:
## his own speed, or KNOCKBACK_SPEED_MAX when that is more). That caps his whole speed, his way
## across the blow's line with his way along it: a runner struck tick after tick, the line turning as
## he is driven, is turned by each blow but never ratcheted faster by the lot. A hard blow
## (SoldierCombat.is_hard_collision on their closing speed) hurts him by that capped change in speed
## (SoldierCombat.collision_damage, through the sum below), as ManContact hurts a man by his
## actual change in speed once its caps are laid on (SoldierEnemyContact.accumulate), and then
## fells him with SoldierCombat.prone_chance of the blow's impulse (closing speed times the pair's
## reduced mass, as ManContact reckons it, his footing the ground's friction under him as
## ManContact reads it), drawn once from Replay.rng, the seeded stream
## ManContact draws its falls from. As in ManContact, the fall takes nothing off the hurt, and a
## blow that leaves his speed as it was neither hurts nor fells him. A felled man goes down where
## he is struck and is not carried. Legs take back only what a man is carried (PushBackCollide),
## and the edge of his ground holds only a man carried at it, so with nobody carried `held` holds
## nothing; his hurt is still that of the blow as the legs met it, reckoned before the fall is
## drawn (the sim's own reading; no source here tells of it). The striker of a hard blow keeps the
## momentum that neither the struck man nor `held` took. One who comes up against him with no hard
## blow is checked to the speed he runs at: his body does not drive a running man along faster than
## his legs go (a guess; no source here tells of it).
## The caller strikes a pair once a tick (PushBackCollide). Each hard blow adds its capped change in
## speed to his blows' sum (Crowd.blown), and _hurt hurts him once by the sum when the tick's blows
## are done, as ManContact hurts a man once a tick by his net change in speed: a runner caught
## between a foe who stops him and one who carries him on is hurt by what is left when the two
## changes are summed, not by each in turn. Unlike ManContact, the foe is never hurt on this path,
## and each hard blow draws its own fall (the sim's own reading; no source here tells of it).
static func _struck(c: Crowd, m: int, o: int, i: int, n: Vector2, vi: float, vj: float,
		mi: float, mj: float, together: float, held: float) -> void:
	var vm: float = vi if m == i else vj
	var mm: float = mi if m == i else mj
	var mo: float = mj if m == i else mi
	var closing: float = vj - vi
	var was: Vector2 = c.vel[m]
	var after: Vector2 = SoldierCombat.capped_knockback_velocity(was, n * (together - vm))
	# ManContact neither hurts nor fells a man whose speed the blow left as it was (but for roundoff).
	var hard: bool = SoldierCombat.is_hard_collision(closing)
	if hard and not after.is_equal_approx(was):
		c.blown[m] += after - was
		c.struck_by[m] = c.group[o]
		var impulse: float = closing * mm * mo / (mm + mo)
		var moving: bool = c.own[m].length() > SoldierCombat.STATIC_FRICTION_VELOCITY_GATE
		# His footing is the ground he stands on, as ManContact reads it (GroundField.foot_friction_at), and
		# the grip the water leaves him.
		if Replay.rng.randf() < SoldierCombat.prone_chance(impulse, mm, c.brace[m], moving,
				GroundField.foot_friction_at(c.pos[m]) * (c.grip[m] if m < c.grip.size() else 1.0)):
			c.down[m] = 1
			c.fell[m] = 1
			after = was
			held = 0.0   # nobody is carried, so neither legs nor ground held anything
	c.vel[m] = after
	if hard:
		c.vel[o] += n * (((was - after).dot(n) * mm - held) / mo)
	else:
		c.vel[o] += n * (after - c.vel[o]).dot(n)


## Hurt each man of `c` once by the summed change in speed this tick's hard blows made him
## (Crowd.blown, _struck), and clear the sum. The caller runs it once the tick's blows are done.
static func _hurt(c: Crowd) -> void:
	for k in range(c.blown.size()):
		if c.blown[k] != Vector2.ZERO:
			c.hurt[k] += SoldierCombat.collision_damage(c.blown[k])
			c.blown[k] = Vector2.ZERO


## Lay the blows of the settled crowd `c` on `bodies`, the units gather() read it from, in the same
## order, after scatter() wrote their men back: a felled man lies prone for
## SoldierCombat.PRONE_RISE_TIME, each man loses the health his blows cost him, and each unit that
## lost health reaps its dead (SoldierMelee.reap), the unit of the last man to strike him the killer.
static func _land(bodies: Array[Unit], c: Crowd) -> void:
	if c.fell.find(1) < 0 and c.hurt.count(0.0) == c.hurt.size():
		return   # no blow landed this tick
	var k: int = 0
	var killers: Dictionary = {}
	for u in bodies:
		var n: int = u._sim_soldier_pos.size()
		for i in range(n):
			if c.fell[k] == 1 and i < u._sim_prone.size():
				u._sim_prone[i] = SoldierCombat.PRONE_RISE_TIME
			if c.hurt[k] > 0.0 and i < u._sim_soldier_hp.size():
				u._sim_soldier_hp[i] -= c.hurt[k]
				killers[u] = bodies[c.struck_by[k]]
			k += 1
	for u in killers:
		SoldierMelee.reap(u as Unit, killers[u] as Unit)
