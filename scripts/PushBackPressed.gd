class_name PushBackPressed
extends PushBackOut
## What contact leaves in the push-back's crowd (PushBackCrowd) as the tick goes on: who is held
## where (rock_n, fence_n, in_press, held_fast) and who pressed whom (presses): what
## SoldierPressStop and SoldierSqueeze read.

## Per axis, the way the rock last held each man off it this tick (-1, 1, or 0 for none;
## PushBackHold._rock). Whether it still holds him is PushBackHold.rock_holds.
var rock_n := PackedVector2Array()
## Per axis, the way the fence last held each man back in off an edge this tick (-1, 1, or 0 for
## none; PushBackHold._fence). Whether it still holds him is PushBackHold.fence_holds.
var fence_n := PackedVector2Array()
## Who pressed whom this tick (PushBackPart._part).
var presses := Presses.new()
## Per man, each trunk or boulder that held him off it this tick, as (x, y of its centre, how far
## from the centre it held him out; PushBackHold._trunks). Whether each still holds him is
## PushBackHold.trunk_holds.
var trunk_by: Array[PackedVector3Array] = []
## 1 for each man held fast last tick (Unit._sim_held_fast), his own: what his legs answer (_part).
var in_press := PackedByteArray()
## 1 for each man held fast as this tick's contact ends (SoldierPressStop.settle): next in_press.
var held_fast := PackedByteArray()


## Who pressed whom this soldier tick, one entry per ordered pair, the impulse parting them summed
## over the passes: what SoldierSqueezeLinks passes on through a man not driving.
class Presses:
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
