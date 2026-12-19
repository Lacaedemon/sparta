class_name PushBackPart
extends RefCounted
## SoldierPushBack's parting: bodies do not overlap, and comrades stop closing.

const Crowd = preload("res://scripts/PushBackCrowd.gd")


## The way (unit length) two men standing on the very same spot part, from `j` toward `i`: each
## steps out toward the nearest man of his own unit, as he stood when the tick began, so two men
## of neighbouring blocks that stand on one spot each fall back into their own block. Along a
## fixed direction taken from their indices when that gives no way (two men of one unit, or a
## man with no comrade).
static func _out_of(c: Crowd, i: int, j: int) -> Vector2:
	var way: Vector2 = _to_own(c, i) - _to_own(c, j)
	if way.length_squared() > 0.0:
		return way.normalized()
	return Vector2.RIGHT.rotated(TAU * float((i * 31 + j) % 97) / 97.0)


## The way (unit length) from man `m` to the nearest man of his own unit as the tick began; zero
## for a man with none, or one his comrades stand all around at one distance.
static func _to_own(c: Crowd, m: int) -> Vector2:
	var nearest: float = INF
	var way: Vector2 = Vector2.ZERO
	for k in range(c.start.size()):
		if k == m or c.group[k] != c.group[m]:
			continue
		var off: Vector2 = c.start[k] - c.start[m]
		var d_sq: float = off.length_squared()
		if d_sq > SoldierPushBack.COINCIDENT * SoldierPushBack.COINCIDENT and d_sq < nearest:
			nearest = d_sq
			way = off.normalized()
	return way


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
	var n: Vector2 = gap / d if d > SoldierPushBack.COINCIDENT else _out_of(c, i, j)   # j toward i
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
	var ri: float = minf(left[i], mj * need) if j_came > maxf(0.0, i_step) else 0.0
	var rj: float = minf(left[j], mi * need) if i_came > maxf(0.0, j_step) else 0.0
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


## Neither of two touching comrades `i` and `j` of `c` keeps the speed that carries him into the
## other beyond the speed the other draws away at: it only ever trims his own motion.
static func _stop_closing(c: Crowd, i: int, j: int) -> void:
	if c.down[i] == 1 or c.down[j] == 1:
		return
	var gap: Vector2 = c.pos[i] - c.pos[j]
	var d: float = gap.length()
	if d <= SoldierPushBack.COINCIDENT or d > PushBackTouch.touch(c, i, j) * (1.0 + 1e-4):
		return
	var n: Vector2 = gap / d   # from j toward i
	var ci: float = -c.vel[i].dot(n) - maxf(0.0, -c.vel[j].dot(n))
	if ci > 0.0:
		c.vel[i] += n * ci
	var cj: float = c.vel[j].dot(n) - maxf(0.0, c.vel[i].dot(n))
	if cj > 0.0:
		c.vel[j] -= n * cj
