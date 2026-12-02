class_name SoldierFreeSteps
extends RefCounted
## The men of a formed unit who move on their own rather than toward a place in the ranks: a
## rallied man still pulling up from his flight (SoldierBodies.pull_up) and a rider riding a runner
## down (SoldierPursuitStep). SoldierBodies.step steps them here, each from where every man of the
## unit stood when the step began, and writes their new places only after the rest have stepped on
## their places, so no man of the unit reads another's step of the same tick.


## Steps `unit`'s first `n` men who pull up (`pulling`) or chase (`pursuing`) by `delta`, and
## returns [positions, velocities] for every man after those steps; the unit's own arrays are left
## as they were when the step began. A rider who both pulls up and rides a runner down is stepped
## once, by the chase (pull_up passes him over).
static func step(unit: Unit, n: int, pulling: bool, pursuing: bool,
		delta: float) -> Array[PackedVector2Array]:
	var start_pos: PackedVector2Array = unit._sim_soldier_pos.duplicate()
	var start_vel: PackedVector2Array = unit._sim_body_vel.duplicate()
	var moved_pos: PackedVector2Array = start_pos.duplicate()
	var moved_vel: PackedVector2Array = start_vel.duplicate()
	if pulling:
		SoldierBodies.pull_up(unit, n, maxf(SoldierBodies.body_brake_accel_for(unit), unit.decel),
				delta)
		moved_pos = unit._sim_soldier_pos.duplicate()
		moved_vel = unit._sim_body_vel.duplicate()
		unit._sim_soldier_pos = start_pos.duplicate()
		unit._sim_body_vel = start_vel.duplicate()
	if pursuing:
		SoldierPursuitStep.step(unit, n, SoldierBodies._terrain_entry_guard(unit, n), delta)
		for i in range(n):
			if SoldierPursuitStep.chasing(unit, i):
				moved_pos[i] = unit._sim_soldier_pos[i]
				moved_vel[i] = unit._sim_body_vel[i]
		unit._sim_soldier_pos = start_pos
		unit._sim_body_vel = start_vel
	return [moved_pos, moved_vel]
