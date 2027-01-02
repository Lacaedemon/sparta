class_name PushBackStopInto
extends RefCounted
## SoldierPushBack's stop of one man against another held fast (SoldierPressStop).
## native/src/ copies this in C++ (native/README.md): change both together.

const Crowd = preload("res://scripts/PushBackCrowd.gd")


## Man `i` of `c`, touching man `j`, who cannot go the unit way `w`, keeps no speed along w beyond
## what `j` goes along it, and none along w when j comes back against it: he stops on j, he is not
## carried back by him. Across w he goes on as he was. Returns whether it trimmed i's, by however
## little: a speed into a man held fast is kept tick to tick.
static func stop_into(c: Crowd, i: int, j: int, w: Vector2) -> bool:
	if c.down[i] == 1 or c.down[j] == 1 or not PushBackTouch.touching(c, i, j):
		return false
	var ci: float = c.vel[i].dot(w) - maxf(0.0, c.vel[j].dot(w))
	if ci <= 0.0:
		return false
	c.vel[i] -= w * ci
	return true
