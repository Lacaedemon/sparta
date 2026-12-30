class_name PushBackPressed
extends PushBackOut
## What contact leaves of who is held where in the push-back's crowd (PushBackCrowd) as the tick
## goes on: what SoldierPressStop reads.

## Per axis, the way the rock last held each man off it this tick (-1, 1, or 0 for none;
## PushBackHold._rock). Whether it still holds him is PushBackHold.rock_holds.
var rock_n := PackedVector2Array()
## Per axis, the way the fence last held each man back in off an edge this tick (-1, 1, or 0 for
## none; PushBackHold._fence). Whether it still holds him is PushBackHold.fence_holds.
var fence_n := PackedVector2Array()
## The trunk or boulder that last held each man off it this tick, as (x, y of its centre, how far
## from the centre it held him out; z -1 for none; PushBackHold._trunks). Whether it still holds him
## is PushBackHold.trunk_holds.
var trunk_by := PackedVector3Array()
## 1 for each man held fast last tick (Unit._sim_held_fast), his own: what his legs answer (_part).
var in_press := PackedByteArray()
## 1 for each man held fast as this tick's contact ends (SoldierPressStop.settle): next in_press.
var held_fast := PackedByteArray()
