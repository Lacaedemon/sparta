class_name GivingGround
extends RefCounted
## A block that comes out of a fight facing it (Unit._fighting_withdrawal_step) gives ground man by
## man. Every man steps back at his own walk, his face to the foe, the men in reach of the foe with
## the rest, and dresses on his comrades as he goes. The block has no mark behind it to be drawn
## to: it stands where its men stand (read_off_men).

## Ticks a man on his way back from a fight needs to be heard in full again (_word_of_each), at most 255.
## Unit._off_his_place counts them down to 1, and holds that till he is back in his place.
const LOST_FOR := 240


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
## men's mean offset from their places in `slots`, each man counted by his word (_word_of_each), all of
## it at once, so it neither leads them nor holds them back. `ahead` is a step they have taken that the
## block has yet to take itself.
## With every man away, or while it turns in place, the block keeps where it stood from the middle of
## its men, and nothing else moves it: read off their places instead, it would jump by as much as they
## had strayed, and jump back as soon as one file had its place again. While they are only on their way
## back it comes to stand on them at a walk.
static func read_off_men(unit: Unit, slots: PackedVector2Array, delta: float, ahead := Vector2.ZERO,
		at_blows := PackedInt32Array()) -> void:
	var n: int = slots.size()
	var middle := Vector2.ZERO
	for p in unit._sim_soldier_pos:
		middle += p / float(n)
	var off := Vector2.ZERO
	var words := 0.0
	var surest := 0.0
	# While the block turns in place its men stand and their places swing round under them, so no man's
	# place says where the block is either.
	if not (unit.is_maneuver_turning() and unit._pos_at_step.size() == n):
		var word: PackedFloat32Array = _word_of_each(unit, slots, at_blows)
		for i in range(n):
			if word[i] > 0.0:
				off += (unit._sim_soldier_pos[i] - slots[i] - ahead) * word[i]
				words += word[i]
				surest = maxf(surest, word[i])
	if words > 0.0:
		off /= words
	if surest < 1.0:
		var kept: Vector2 = _as_it_stood(unit, slots, middle)
		off = kept + (off - kept).limit_length(unit.walk_speed * delta) if words > 0.0 else kept
	unit._body_follow_vel = off / delta if delta > 0.0 else Vector2.ZERO
	unit.position += off
	unit._stood_off = unit.position - middle
	unit._stood_tick = Engine.get_physics_frames()


## The step that keeps `unit` where it stood from the `middle` of its men.
static func _as_it_stood(unit: Unit, slots: PackedVector2Array, middle: Vector2) -> Vector2:
	if unit._stood_tick == Engine.get_physics_frames() - 1:
		return middle + unit._stood_off - unit.position
	# The first tick of a fight: as far as they went in it, or to their places where that is not known.
	var before: PackedVector2Array = unit._pos_at_step if unit._pos_at_step.size() == slots.size() else slots
	var went: Vector2 = middle
	for p in before:
		went -= p / float(before.size())
	return went


## How much each man of `unit` says of where it stands, 0 to 1: nothing while he is one of those
## `at_blows`, has gone in on a foe or is on his way to a new place, and all of it once he stands in his
## place in `slots`. A man on his way back from the fight is heard more with every tick (LOST_FOR): he
## belongs to the block again, and one the press keeps from his place for good must hold it back. So is
## a man stepping up while the block is on the move, or it would leave him behind. While it stands and
## fights he says nothing: he comes up to the men in front of him, and they do not go back to him.
static func _word_of_each(unit: Unit, slots: PackedVector2Array, at_blows: PackedInt32Array) -> PackedFloat32Array:
	var n: int = slots.size()
	var away: PackedByteArray = unit._off_his_place
	if away.size() != n or unit._stood_tick != Engine.get_physics_frames() - 1:   # a fight begun afresh
		away = PackedByteArray()
		away.resize(n)
	var walks: bool = unit.couple_transit_active(n)
	var moves: bool = unit.state == Unit.State.MOVING
	var word := PackedFloat32Array()
	word.resize(n)
	for i in range(n):
		if unit._sim_soldier_pos[i].distance_to(slots[i]) <= Unit.REFORM_SETTLE_EPS:
			away[i] = 0
			if walks:
				unit._couple_transit[i] = 0
		if i < unit._going_in.size() and unit._going_in[i] != 0:
			away[i] = LOST_FOR
		elif walks and unit._couple_transit[i] != 0:
			if away[i] == 0:
				away[i] = LOST_FOR
			elif moves:
				away[i] = maxi(1, away[i] - 1)
		elif away[i] > 1:
			away[i] -= 1
		word[i] = 1.0 - maxf(0.0, away[i] - 1.0) / (LOST_FOR - 1.0)
	unit._off_his_place = away
	for i in at_blows:
		word[i] = 0.0
	return word


## The men of `unit` its fight has sent to other places than their own, along its front
## (SoldierBodies.step): where they stand off their own says nothing of where the block stands, and
## read with the rest they would lead it off toward the places they are going to.
static func men_at_blows(unit: Unit) -> PackedInt32Array:
	if not unit.is_engaged() or unit._engaged_target_soldier_count != unit._sim_soldier_pos.size():
		return PackedInt32Array()
	return unit._engaged_target_pairing_engaged
