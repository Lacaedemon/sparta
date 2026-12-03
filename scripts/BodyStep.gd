class_name BodyStep
extends RefCounted
## The stretch of a battle tick in which every unit's bodies step (Battle._on_soldier_tick). While
## it runs, a man reads another unit's men where they stood when it began (Unit.seen_bodies), so no
## answer hangs on which unit steps first.

## True from begin() to end().
static var stepping: bool = false
## True from hold() to end(): the stretch of the soldier tick in which no man and no unit's position
## moves except through the step's start-of-step reads, so a reading of where a unit's men stand
## holds for all of it (SoldierCornered._spread). Outside it a unit's tick, the couple or a wheel
## can move them at any time.
static var still: bool = false
## Counts the stretches, so a reading taken in one is never used in another.
static var epoch: int = 0


## Mark the still stretch begun: Battle calls it once the passes that move bodies before the step
## have run.
static func hold() -> void:
	still = true
	epoch += 1


## Note where every man of `units` stands before the bodies step (Unit._pos_at_step), and mark the
## step begun.
static func begin(units: Array) -> void:
	for o in units:
		var u: Unit = o as Unit
		if u != null:
			u._pos_at_step = u._sim_soldier_pos.duplicate()   # packed arrays are shared by reference
	stepping = true
	epoch += 1


## Mark the bodies' step ended: men read each other where they stand again, and the still stretch
## is over.
static func end() -> void:
	stepping = false
	still = false
	epoch += 1
