class_name PushBackPart
extends RefCounted
## SoldierPushBack's parting: bodies do not overlap.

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
