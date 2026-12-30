class_name PushBackPart
extends RefCounted
## SoldierPushBack's parting: bodies do not overlap.

const Crowd = preload("res://scripts/PushBackCrowd.gd")


## One pass over the `pairs` of `c`, back to front if `back`: part the two men of each pair whose
## bodies overlap. Looks only at pairs with a man `hot` marks, and returns how many it looked at.
## `touch_sq` holds each pair's touching distance squared. The impulse J parts two men by exactly the
## overlap this tick. A man the other presses (see the class doc) pushes back on him with the
## impulse that would undo the overlap left (the other's mass times the parting speed asked), up to
## what his strength has left this tick (`left`); the ground under him takes it, so he is moved by
## J less his push and the other by the rest. Who pressed whom, with J, goes to Crowd.presses
## (SoldierSqueeze reads the force on each man from it once contact is done). Marks each man it
## moves in `heat`.
static func _part(c: Crowd, pairs: PackedInt32Array, touch_sq: PackedFloat32Array,
		hot: PackedByteArray, back: bool, delta: float, left: PackedFloat32Array,
		heat: PackedByteArray) -> int:
	# The crowd's own arrays, read into locals once for the walk: what is written here is written there.
	var pos: PackedVector2Array = c.pos
	var start: PackedVector2Array = c.start
	var step: PackedVector2Array = c.step
	var group: PackedInt32Array = c.group
	var radius: PackedFloat32Array = c.radius
	var mass: PackedFloat32Array = c.mass
	var pace: PackedFloat32Array = c.pace
	var down: PackedByteArray = c.down
	var dresses: PackedInt32Array = c.dresses
	var in_press: PackedByteArray = c.in_press
	var count: int = pairs.size() / 2
	var looked: int = 0
	for m in range(count):
		var q: int = count - 1 - m if back else m
		var i: int = pairs[2 * q]
		var j: int = pairs[2 * q + 1]
		if hot[i] == 0 and hot[j] == 0:
			continue
		looked += 1
		var gap: Vector2 = pos[i] - pos[j]
		if pos[i].distance_squared_to(pos[j]) >= touch_sq[q] or down[i] == 1 or down[j] == 1:
			continue
		var reach: float = c.group_touch[group[i]] if group[i] == group[j] else radius[i] + radius[j]
		var d_sq: float = gap.length_squared()
		# Bodies that began the tick inside each other step apart at walking pace this tick.
		var began: float = start[i].distance_to(start[j])
		if began < reach:
			reach = minf(reach, began + minf(pace[i], pace[j]) * delta)
		if d_sq >= reach * reach:
			continue
		var d: float = sqrt(d_sq)
		if reach - d <= PushBackRoundoff.at(start[i]):
			continue   # parted already, but for the roundoff of where they stand (PushBackTouch)
		# From j toward i.
		var n: Vector2 = gap / d if d > SoldierPushBack.COINCIDENT else PushBackSameSpot._out_of(c, i, j)
		var need: float = (reach - d) / delta   # the parting speed this tick asks for
		var mi: float = maxf(mass[i], 0.01)
		var mj: float = maxf(mass[j], 0.01)
		# A man is pressed by the other when the other has come at him this tick (his own step and
		# every shove so far, together) further than he has stepped at the other of his own accord.
		# He then pushes back on the overlap left this pass, so a shove answered in an earlier pass
		# is not answered twice; two men standing touching press each other with nothing, and a man
		# driving into another is not pressed by him, however far he is shoved back.
		var i_step: float = -step[i].dot(n)
		var j_step: float = step[j].dot(n)
		var i_came: float = -(pos[i] - start[i]).dot(n)
		var j_came: float = (pos[j] - start[j]).dot(n)
		# Nor does a man push back on the comrade he dresses on (PushBackDress): he yields to him.
		# A man held fast last tick (Crowd.in_press) stepping away from the other goes with it, his
		# legs not bracing him, so a file drives its whole weight into the man it presses; any other
		# man holds to his own step on his legs, so he keeps his file. A step away shorter than the
		# roundoff of where he stands is no step (PushBackRoundoff), so he braces.
		var i_pressed: bool = j_came > maxf(0.0, i_step)
		var j_pressed: bool = i_came > maxf(0.0, j_step)
		var i_braces: bool = i_step >= -PushBackRoundoff.at(start[i]) or in_press[i] == 0
		var j_braces: bool = j_step >= -PushBackRoundoff.at(start[j]) or in_press[j] == 0
		var ri: float = minf(left[i], mj * need) if i_pressed and dresses[i] != j and i_braces else 0.0
		var rj: float = minf(left[j], mi * need) if j_pressed and dresses[j] != i and j_braces else 0.0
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
		if i_pressed:
			c.presses.note(j, i, big_j, pos.size())
		if j_pressed:
			c.presses.note(i, j, big_j, pos.size())
		if big_j > ri:
			pos[i] += n * ((big_j - ri) / mi * delta)
			heat[i] = 1
		if big_j > rj:
			pos[j] -= n * ((big_j - rj) / mj * delta)
			heat[j] = 1
	return looked
