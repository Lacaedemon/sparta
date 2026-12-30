class_name SteppingUp
extends RefCounted
## When a man falls in a fight or under fire, the men behind him in his file step up to close it (Asclepiodotus 3:
## when a file-leader falls, the man behind him moves forward and holds the line together). They
## stand off their places until they have, and that says nothing of where the block stands: read
## with the rest, each man lost would set the whole block back instead. So they are noted as on
## their way (Unit._couple_transit), and the block goes by the others until each has arrived
## (GivingGround.read_off_men, SoldierBodies.couple).


## Whether a man of `unit` has fallen and not yet been taken out of its ranks.
static func has_fallen(unit: Unit) -> bool:
	for hp in unit._sim_soldier_hp:
		if hp <= 0.0:
			return true
	return false


## Whether the men of `unit` go to places in its block, which then goes by them (SoldierBodies.couple):
## not where they go by each other (SoldierKeeping), run, or stand in a square, nor while it turns. Nor
## where the files stand too close for a man of a short rear rank to pass between two others: he may be
## held up for good, and the block goes back to him.
static func goes_by_its_block(unit: Unit) -> bool:
	return unit.state != Unit.State.ROUTING and not unit.in_square() \
			and not unit.keeps_relationally(unit.soldiers) and not unit.explicatio_drill_active() \
			and not unit.is_order_turning() and not unit.is_wheeling() \
			and not unit.is_maneuver_turning() and unit.frontage_anchor_offset == 0.0 \
			and 0.5 * unit.file_pitch_wu() >= SoldierBodies.standoff_min_sep(unit)


## The middle of the front rank of `unit`, from where the block stands, with `count` men in it.
static func front_middle(unit: Unit, count: int) -> Vector2:
	return _middle_of_front(unit, unit.soldier_world_slots(count)) - unit.position


## Where each of `unit`'s `count` men has his place, from the middle of its front rank.
static func places(unit: Unit, count: int) -> PackedVector2Array:
	var out: PackedVector2Array = unit.soldier_world_slots(count)
	var middle: Vector2 = _middle_of_front(unit, out)
	for i in range(count):
		out[i] -= middle
	return out


static func _middle_of_front(unit: Unit, out: PackedVector2Array) -> Vector2:
	var ahead: Vector2 = Vector2.UP.rotated(unit.soldier_block_world_angle())   # the way its files run
	var front: float = -INF
	for p in out:
		front = maxf(front, p.dot(ahead))
	var middle := Vector2.ZERO
	var abreast: int = 0
	for p in out:
		if front - p.dot(ahead) <= Unit.REFORM_SETTLE_EPS:
			middle += p
			abreast += 1
	return middle / float(maxi(1, abreast))


## Note the men of `unit` whose places have changed since `before` (places), when the men at the
## indices in `dead` were still standing: those who step up, and those of a short rear rank who close
## in to its middle. For `timeout_sec` at most, so that men held up for good are read again. Men
## already on their way stay so.
static func note(unit: Unit, before: PackedVector2Array, dead: PackedInt32Array, timeout_sec: float) -> void:
	var now: PackedVector2Array = places(unit, unit.soldiers)
	if before.size() != now.size() + dead.size():
		return
	var flags: PackedByteArray = unit._couple_transit
	if not unit.couple_transit_active(now.size()):
		flags = PackedByteArray()
		flags.resize(now.size())
	var k: int = 0
	for i in range(before.size()):
		if dead.has(i):
			continue
		if before[i].distance_to(now[k]) > Unit.REFORM_SETTLE_EPS:
			flags[k] = 1
		k += 1
	if flags.has(1):
		unit._couple_transit = flags
		unit._couple_transit_until_tick = Engine.get_physics_frames() \
				+ ceili(timeout_sec * SimClock.ticks_per_s)
