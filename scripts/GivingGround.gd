class_name GivingGround
extends RefCounted
## A block that comes out of a fight facing it (Unit._fighting_withdrawal_step) gives ground man by
## man. Every man steps back at his own walk, his face to the foe, the men in reach of the foe with
## the rest, and dresses on his comrades as he goes. The block has no mark behind it to be drawn
## to: it stands where its men stand (read_off_men).


## The way and the speed each man of `unit` steps back this tick: straight back from the way the
## block faces, at his walk or the fastest he can go backward, whichever is slower, picking up from
## the pace he is going at the unit's own acceleration.
static func pace_back(unit: Unit, delta: float) -> Vector2:
	var pace: float = minf(unit.walk_speed, unit.jog_speed * unit.back_speed_fraction) \
			* unit.formation_speed_factor()
	if PathField.active != null:
		pace *= PathField.active.speed_at(unit.position)
	pace *= WaterUnderfoot.block_pace(unit, -unit.facing.normalized(), pace)
	unit._current_speed = move_toward(unit._current_speed, pace, unit.accel * delta)
	return -unit.facing.normalized() * unit._current_speed


## Whether a man of `unit` in reach of a foe takes his own step back this tick.
static func under_way(unit: Unit) -> bool:
	return unit._withdrawal_peeling and unit.state == Unit.State.MOVING


## Lay `unit`'s slot grid on its men as they stand after this tick's step: `position` moves by the
## men's mean offset from their places in `slots`, all of it at once, so it neither leads them nor
## holds them back.
static func read_off_men(unit: Unit, slots: PackedVector2Array, delta: float) -> void:
	var off := Vector2.ZERO
	for i in range(slots.size()):
		off += unit._sim_soldier_pos[i] - slots[i]
	off /= float(slots.size())
	unit._body_follow_vel = off / delta if delta > 0.0 else Vector2.ZERO
	unit.position += off
