class_name PushBackCollide
extends RefCounted
## SoldierPushBack's collisions between touching enemies.

const Crowd = preload("res://scripts/PushBackCrowd.gd")


## Two touching enemies `i` and `j` of `c` coming together collide: neither is rock to the other.
## Their speeds along the line between them become one, the speed their momentum carries on at
## (each man's mass, Crowd.mass, from SoldierCombat.profile_for: his body and any mount, in kg
## over its 80 kg baseline), so a horseman driving into a footman carries him back and is slowed
## by him as their masses say, not stopped dead. The man driven back then pushes back with his
## own legs, with what his strength has left this tick (`left`, after _part), which slows them
## both, down to his own speed that way (a stand, for a man who was not going that way) and no
## further. Nor is he carried faster than his own speed toward the edge of his ground beyond what
## he can pull up from short of it (_carry_cap): the ground holds the pair there, as the rock
## holds a body. `before` is each man's velocity as his own step left it. The blow's force
## on both is the impulse _part parted their bodies with, already in their compression. Only their
## speeds along the line between them change. The caller has found them touching. A running man is
## struck by the enemy once a tick (PushBackStruck._struck): `blow[q]`, for this pair `q` of the
## caller's, is set once he has been, and from then on this tick the pair's speeds are left as the
## blow left them, though the striker still comes on at him; he meets him again next tick. Returns
## whether their speeds changed.
static func _collide(c: Crowd, i: int, j: int, left: PackedFloat32Array, before: PackedVector2Array,
		delta: float, blow: PackedByteArray, q: int) -> bool:
	if c.down[i] == 1 or c.down[j] == 1 or blow[q] == 1:
		return false
	var gap: Vector2 = c.pos[i] - c.pos[j]
	var d: float = gap.length()
	if d <= SoldierPushBack.COINCIDENT:
		return false
	var n: Vector2 = gap / d   # from j toward i
	var vi: float = c.vel[i].dot(n)
	var vj: float = c.vel[j].dot(n)
	# Closing at all: j comes on at i however little faster. A speed is carried tick to tick, so no
	# closing speed is too small to bring one into the other. Speeds a blow has made one may read a
	# float apart along a slant; the caller passes such a pair by until another pair's blow changes
	# one of their speeds (PushBackSpeeds._contact_speeds).
	if vj - vi <= 0.0:
		return false
	var mi: float = maxf(c.mass[i], 0.01)
	var mj: float = maxf(c.mass[j], 0.01)
	var together: float = (mi * vi + mj * vj) / (mi + mj)
	var met: float = together   # before his legs and the ground take their share
	# Whoever the pair is carried away from the other: i when they go along n, j against it. His
	# speed that way before this blow (`own`) is not this man's doing: his legs take back only what
	# he is carried faster than that, so a man caught from behind running is never braked by them.
	# His speed is read as his own step left it (`before`), so speed an earlier blow this tick gave
	# him is resisted as any carry is.
	var pressed: int = i if together > 0.0 else j
	var way: Vector2 = n * signf(together)   # the way the pair is carried
	var own: float = maxf(0.0, before[pressed].dot(way))
	var push: float = clampf((absf(together) - own) * (mi + mj), 0.0, left[pressed])
	left[pressed] -= push
	together -= signf(together) * push / (mi + mj)
	# The edge of his ground caps what he is carried at beyond his own speed: a man running for the
	# edge himself runs on.
	var cap: float = PushBackGround._carry_cap(c, pressed, way, delta)
	together = signf(together) * minf(absf(together), maxf(own, cap))
	# A running man struck by an enemy is hurt and may be felled, and carried no faster than a blow
	# drives a man (PushBackStruck). He is struck whichever of the two is carried, or neither, as
	# ManContact hurts a man by his own change in speed whoever is carried. What the legs and the
	# ground took (`held`) the striker no longer has either; a felled man is not carried, so nothing
	# was carried, and the legs spent nothing.
	if c.runs[i] != c.runs[j]:
		var m: int = i if c.runs[i] == 1 else j
		var held: float = (met - together) * (mi + mj)
		PushBackStruck._struck(c, m, i + j - m, i, n, vi, vj, mi, mj, together, held)
		if c.down[m] == 1:
			left[pressed] += push
		blow[q] = 1
		return true
	c.vel[i] += n * (together - vi)
	c.vel[j] += n * (together - vj)
	return true
