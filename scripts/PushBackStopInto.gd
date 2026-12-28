class_name PushBackStopInto
extends RefCounted
## SoldierPushBack's stop of one man against another held fast (SoldierPressStop).

const Crowd = preload("res://scripts/PushBackCrowd.gd")


## Man `i` of `c`, touching man `j`, keeps no speed into him beyond what `j` draws away at. Returns
## whether it trimmed i's, by however little: a speed into a man held fast is kept tick to tick.
static func stop_into(c: Crowd, i: int, j: int) -> bool:
	if c.down[i] == 1 or c.down[j] == 1 or not PushBackTouch.touching(c, i, j):
		return false
	var n: Vector2 = (c.pos[i] - c.pos[j]).normalized()   # from j toward i
	var ci: float = -c.vel[i].dot(n) - maxf(0.0, -c.vel[j].dot(n))
	if ci <= 0.0:
		return false
	c.vel[i] += n * ci
	return true
