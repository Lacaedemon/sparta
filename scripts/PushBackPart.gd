class_name PushBackPart
extends RefCounted
## SoldierPushBack's parting: bodies do not overlap, and comrades stop closing.

const Crowd = preload("res://scripts/PushBackCrowd.gd")


## Part men `i` and `j` of `c` if their bodies overlap. The impulse J parts them by exactly the
## overlap this tick. A man the other presses (see the class doc) pushes back on him with the
## impulse that would undo the overlap left (the other's mass times the parting speed asked), up to
## what his strength has left this tick (`left`); the ground under him takes it, so he is moved by
## J less his push and the other by the rest. J is added, as a force, to both men's compression.
## Marks each man it moves in `heat`.
static func _part(c: Crowd, i: int, j: int, delta: float, left: PackedFloat32Array,
		heat: PackedByteArray) -> void:
	if c.down[i] == 1 or c.down[j] == 1:
		return
	var gap: Vector2 = c.pos[i] - c.pos[j]
	var reach: float = PushBackTouch.touch(c, i, j)
	var d_sq: float = gap.length_squared()
	# Bodies that began the tick inside each other step apart at walking pace this tick.
	var began: float = c.start[i].distance_to(c.start[j])
	if began < reach:
		reach = minf(reach, began + minf(c.pace[i], c.pace[j]) * delta)
	if d_sq >= reach * reach:
		return
	var d: float = sqrt(d_sq)
	if reach - d <= PushBackTouch._roundoff(c, i):
		return   # parted already, but for the roundoff of where they stand
	# From j toward i.
	var n: Vector2 = gap / d if d > SoldierPushBack.COINCIDENT else PushBackSameSpot._out_of(c, i, j)
	var need: float = (reach - d) / delta   # the parting speed this tick asks for
	var mi: float = maxf(c.mass[i], 0.01)
	var mj: float = maxf(c.mass[j], 0.01)
	# A man is pressed by the other when the other has come at him this tick (his own step and
	# every shove so far, together) further than he has stepped at the other of his own accord. He
	# then pushes back on the overlap left this pass, so a shove answered in an earlier pass is not
	# answered twice; two men standing touching press each other with nothing, and a man driving
	# into another is not pressed by him, however far he is shoved back.
	var i_step: float = -c.step[i].dot(n)
	var j_step: float = c.step[j].dot(n)
	var i_came: float = -(c.pos[i] - c.start[i]).dot(n)
	var j_came: float = (c.pos[j] - c.start[j]).dot(n)
	# Nor does a man push back on the comrade he dresses on (PushBackDress): he yields to him.
	var ri: float = minf(left[i], mj * need) \
			if j_came > maxf(0.0, i_step) and c.dresses[i] != j else 0.0
	var rj: float = minf(left[j], mi * need) \
			if i_came > maxf(0.0, j_step) and c.dresses[j] != i else 0.0
	var mu: float = 1.0 / (1.0 / mi + 1.0 / mj)
	var big_j: float = mu * (need + ri / mi + rj / mj)
	if big_j < ri:
		big_j = mj * need + rj   # i holds his ground: j gives all of it
		ri = big_j
	elif big_j < rj:
		big_j = mi * need + ri   # j holds his ground
		rj = big_j
	left[i] -= ri
	left[j] -= rj
	if big_j > ri:
		c.pos[i] += n * ((big_j - ri) / mi * delta)
		heat[i] = 1
	if big_j > rj:
		c.pos[j] -= n * ((big_j - rj) / mj * delta)
		heat[j] = 1
	c.compression[i] += big_j / delta
	c.compression[j] += big_j / delta


## Two touching comrades `i` and `j` of `c` who come together go on together along the line between
## them, at the speed their momentum gives both. But a man who stands has his feet planted: a blow
## that does not overcome his grip on the ground (SoldierCollision.overcomes_static_friction, the
## rule a struck defender stands by) goes into it, and he stops the other. A man on the move has no
## such hold, so two men running jostle, the one struck carried on as much as the other is checked;
## nor does he set his feet against the comrade he dresses on (PushBackDress).
## `before` is each man's velocity as his own step left it. Neither gains energy by it: the speed
## they share lies between the two they came with.
static func _go_together(c: Crowd, i: int, j: int, before: PackedVector2Array) -> void:
	if c.down[i] == 1 or c.down[j] == 1:
		return
	var gap: Vector2 = c.pos[i] - c.pos[j]
	var d: float = gap.length()
	if d <= SoldierPushBack.COINCIDENT or d > PushBackTouch.touch(c, i, j) * (1.0 + 1e-4):
		return
	var n: Vector2 = gap / d   # from j toward i
	var vi: float = c.vel[i].dot(n)
	var vj: float = c.vel[j].dot(n)
	if vj <= vi:
		return   # not closing
	var mi: float = maxf(c.mass[i], 0.01)
	var mj: float = maxf(c.mass[j], 0.01)
	var together: float = (mi * vi + mj * vj) / (mi + mj)
	var blow: float = (vj - vi) * mi * mj / (mi + mj)   # the momentum that passes between them
	var struck: int = i if absf(vi) < absf(vj) else j   # the slower: the one who may have his feet set
	var other: int = j if struck == i else i
	if c.dresses[struck] != other and not SoldierCollision.overcomes_static_friction(
			blow, before[struck].length_squared(), c.mass[struck], c.brace[struck]):
		together = vi if struck == i else vj
	c.vel[i] += n * (together - vi)
	c.vel[j] += n * (together - vj)
