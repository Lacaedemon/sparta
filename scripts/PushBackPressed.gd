class_name PushBackPressed
extends PushBackOut
## What contact leaves of who is held where in the push-back's crowd (PushBackCrowd) as the tick
## goes on: what SoldierPressStop reads.

## The way the rock last held each man off it this tick (a unit vector); zero for none.
var rock_n := PackedVector2Array()
## Per axis, the way the fence last held each man back in off an edge this tick (-1, 1, or 0 for
## none; PushBackHold._fence). Whether it still holds him is PushBackHold.fence_holds.
var fence_n := PackedVector2Array()
## 1 for each man held fast last tick (Unit._sim_held_fast), his own: what his legs answer (_part).
var in_press := PackedByteArray()
## 1 for each man held fast as this tick's contact ends (SoldierPressStop.settle): next in_press.
var held_fast := PackedByteArray()
