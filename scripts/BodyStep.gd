class_name BodyStep
extends RefCounted
## The stretch of a battle tick in which every unit's bodies step (Battle._on_soldier_tick). While
## it runs, every read one unit makes of another's men or position goes through Unit.seen_bodies
## and Unit.seen_position, which give them where they stood when it began (the perception cull and
## its foe list, ManScan and ManFoes; the LINES refuge, SoldierFlight; the cornered test, the way
## out and their foe cull, SoldierCornered and SoldierBreakOut; the look-rounds; the enemy grid a
## square's engaged pick may first build mid-step, SoldierEnemyProximity), so no answer hangs on
## which unit steps first. The other grids of other units' men are built before the step.

## True from begin() to end().
static var stepping: bool = false
## True from hold() to end(): the stretch of the soldier tick in which what one unit reads of
## another's men and position through Unit.seen_bodies and Unit.seen_position does not change.
## Before the step nothing moves them; during it a unit's own step does (its men, and its position
## when an explicatio drill ends), but those reads give where they stood when it began. So a
## reading of where a unit's men stand, taken through them, holds for all of it
## (SoldierCornered._spread). Outside it a unit's tick, the couple or a wheel can move them at any
## time.
static var still: bool = false
## Counts the stretches, so a reading taken in one is never used in another.
static var epoch: int = 0


## Mark the still stretch begun: Battle calls it once the passes that move bodies before the step
## have run.
static func hold() -> void:
	still = true
	epoch += 1


## Note where every man of `units`, and each unit, stands before the bodies step (a man in a wheel,
## before it carried him this tick), and how fast each man is going (Unit._pos_at_step,
## Unit._position_at_step, Unit._vel_at_step), hold none of them off anything yet
## (Unit._held_off), and mark the step begun.
static func begin(units: Array) -> void:
	for o in units:
		var u: Unit = o as Unit
		if u != null:
			var wheeled: bool = u._pos_before_wheel.size() == u._sim_soldier_pos.size()
			u._pos_at_step = u._pos_before_wheel if wheeled \
					else u._sim_soldier_pos.duplicate()   # packed arrays are shared by reference
			u._pos_before_wheel = PackedVector2Array()
			u._vel_at_step = u._sim_body_vel.duplicate()
			u._held_off = PackedVector2Array()
			u._position_at_step = u.position
	stepping = true
	epoch += 1


## Note that the rock or a trunk held man `i` of `u` back by `by` off his own step this tick
## (Unit._held_off).
static func held_off(u: Unit, i: int, by: Vector2) -> void:
	if u._held_off.size() < u._sim_soldier_pos.size():
		u._held_off.resize(u._sim_soldier_pos.size())   # the men held off nothing yet stand at zero
	u._held_off[i] += by


## Mark the bodies' step ended: men read each other where they stand again, and the still stretch
## is over.
static func end() -> void:
	stepping = false
	still = false
	epoch += 1
