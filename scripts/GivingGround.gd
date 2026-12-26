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
## holds them back. `ahead` is a step they have taken that the block has yet to take itself. The men
## `at_blows`, those on their way to new places (Unit._couple_transit) and those who have gone in on a
## foe (Unit._going_in) are left out while others are left to go by.
static func read_off_men(unit: Unit, slots: PackedVector2Array, delta: float, ahead := Vector2.ZERO,
		at_blows := PackedInt32Array()) -> void:
	var n: int = slots.size()
	var left_out := PackedByteArray()
	left_out.resize(n)
	if unit.couple_transit_active(n):
		for i in range(n):
			if unit._sim_soldier_pos[i].distance_to(slots[i]) <= Unit.REFORM_SETTLE_EPS:
				unit._couple_transit[i] = 0
		left_out = unit._couple_transit.duplicate()
	for i in range(mini(n, unit._going_in.size())):
		if unit._going_in[i] != 0:
			left_out[i] = 1   # he has left his place to go in on a foe, or behind one who has
	for i in at_blows:
		left_out[i] = 1
	if left_out.count(0) == 0:
		left_out.fill(0)
	var off := Vector2.ZERO
	for i in range(n):
		if left_out[i] == 0:
			off += unit._sim_soldier_pos[i] - slots[i]
	off = off / float(left_out.count(0)) - ahead
	unit._body_follow_vel = off / delta if delta > 0.0 else Vector2.ZERO
	unit.position += off


## The men of `unit` its fight has sent to other places than their own, along its front
## (SoldierBodies.step): where they stand off their own says nothing of where the block stands, and
## read with the rest they would lead it off toward the places they are going to.
static func men_at_blows(unit: Unit) -> PackedInt32Array:
	if not unit.is_engaged() or unit._engaged_target_soldier_count != unit._sim_soldier_pos.size():
		return PackedInt32Array()
	return unit._engaged_target_pairing_engaged
