class_name BodyStep
extends RefCounted
## The stretch of a battle tick in which every unit's bodies step (Battle._on_soldier_tick). While
## it runs, a man reads another unit's men where they stood when it began (Unit.seen_bodies), so no
## answer hangs on which unit steps first.

## True from begin() to end().
static var stepping: bool = false
## Counts the step's starts and ends, so a reading taken before, during or after the step is told
## apart within one frame (SoldierCornered._spread).
static var epoch: int = 0


## Note where every man of `units` stands before the bodies step (Unit._pos_at_step), and mark the
## step begun.
static func begin(units: Array) -> void:
	for o in units:
		var u: Unit = o as Unit
		if u != null:
			u._pos_at_step = u._sim_soldier_pos.duplicate()   # packed arrays are shared by reference
	stepping = true
	epoch += 1


## Mark the bodies' step ended: men read each other where they stand again.
static func end() -> void:
	stepping = false
	epoch += 1
