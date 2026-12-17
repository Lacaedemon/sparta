class_name PushBackStruck
extends RefCounted
## SoldierPushBack's struck runner: a running man an enemy runs into is knocked down or hurt by the
## blow, by the rule ManContact (SoldierEnemyContact) uses for the men it files, and is never
## carried along faster than a blow may drive a man.

const Crowd = preload("res://scripts/PushBackCrowd.gd")


## Running man `m` of `c` is struck by enemy `o`, `n` the unit line from `j` toward `i` of the pair
## (`m` and `o` are `i` and `j` in some order), `vi` and `vj` their speeds along `n` before the
## blow, `mi` and `mj` their masses, `together` the speed along `n` the blow would carry the pair at,
## and `own` his speed the way he is carried (`together`'s sign) as his own step left him.
## A hard blow (SoldierCombat.is_hard_collision on their closing speed) fells him with
## SoldierCombat.prone_chance of the blow's impulse (closing speed times the pair's reduced mass, as
## ManContact reckons it), drawn once from Replay.rng, the seeded stream ManContact draws its falls
## from. A felled man goes down where he is struck and is not carried. A man still on his feet is
## carried no faster than a blow drives a man (SoldierCombat.capped_knockback_velocity: his own
## speed, or KNOCKBACK_SPEED_MAX when that is more). Then the hard blow hurts him by the change in
## speed it actually made (SoldierCombat.collision_damage), as ManContact hurts a man by his actual
## change in speed once its caps are laid on (SoldierEnemyContact.accumulate): nothing for a man
## felled where he stood, the capped change for a man still on his feet. The striker keeps the
## momentum the struck man did not take. The caller strikes a pair once a tick (PushBackCollide).
static func _struck(c: Crowd, m: int, o: int, i: int, n: Vector2, vi: float, vj: float,
		mi: float, mj: float, together: float, own: float) -> void:
	var vm: float = vi if m == i else vj
	var vo: float = vj if m == i else vi
	var mm: float = mi if m == i else mj
	var mo: float = mj if m == i else mi
	var closing: float = vj - vi
	var after: float = together
	var hard: bool = SoldierCombat.is_hard_collision(closing)
	if hard:
		var impulse: float = closing * mm * mo / (mm + mo)
		var moving: bool = c.own[m].length() > SoldierCombat.STATIC_FRICTION_VELOCITY_GATE
		if Replay.rng.randf() < SoldierCombat.prone_chance(impulse, mm, c.brace[m], moving):
			c.down[m] = 1
			c.fell[m] = 1
			after = vm
	if c.down[m] == 0:
		var cap: float = maxf(own, SoldierCombat.KNOCKBACK_SPEED_MAX)
		after = signf(after) * minf(absf(after), cap)
	if hard and after != vm:   # ManContact hurts no man whose speed the blow left as it was
		c.hurt[m] += SoldierCombat.collision_damage(n * (after - vm))
		c.struck_by[m] = c.group[o]
	var vo_after: float = vo + mm * (vm - after) / mo
	c.vel[m] += n * (after - vm)
	c.vel[o] += n * (vo_after - vo)


## Lay the blows of the settled crowd `c` on `bodies`, the units gather() read it from, in the same
## order, after scatter() wrote their men back: a felled man lies prone for
## SoldierCombat.PRONE_RISE_TIME, each man loses the health his blows cost him, and each unit that
## lost health reaps its dead (SoldierMelee.reap), the unit of the last man to strike him the killer.
static func _land(bodies: Array[Unit], c: Crowd) -> void:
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
