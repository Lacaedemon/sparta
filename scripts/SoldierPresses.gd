class_name SoldierPresses
extends RefCounted
## Who pressed whom this soldier tick (PushBackPart._part), one entry per ordered pair, the impulse
## parting them summed over the passes: what SoldierSqueezeLinks passes on through a man not driving.

var from := PackedInt32Array()
var to := PackedInt32Array()
var j := PackedFloat32Array()
var _at := {}


## Note that man `p_from` pressed man `p_to` (of a crowd of `men`), parted by impulse `p_j`.
func note(p_from: int, p_to: int, p_j: float, men: int) -> void:
	var key: int = p_from * men + p_to
	var at: int = _at.get(key, -1)
	if at < 0:
		_at[key] = from.size()
		from.append(p_from)
		to.append(p_to)
		j.append(p_j)
	else:
		j[at] += p_j
