class_name SteppingUp
extends RefCounted
## When a man falls in a fight, the men behind him in his file step up to close it (Asclepiodotus 3:
## when a file-leader falls, the man behind him moves forward and holds the line together). They
## stand off their places until they have, and that says nothing of where the block stands: read
## with the rest, each man lost would set the whole block back instead. So they are noted as on
## their way (Unit._couple_transit), and the block goes by the others until each has arrived
## (GivingGround.read_off_men).


## Whether a man of `unit` has fallen and not yet been taken out of its ranks.
static func has_fallen(unit: Unit) -> bool:
	for hp in unit._sim_soldier_hp:
		if hp <= 0.0:
			return true
	return false


## Where each of `unit`'s `count` men has his place, from the middle of its front rank.
static func places(unit: Unit, count: int) -> PackedVector2Array:
	var out: PackedVector2Array = unit.soldier_world_slots(count)
	var ahead: Vector2 = unit.facing.normalized()
	var front: float = -INF
	for p in out:
		front = maxf(front, p.dot(ahead))
	var middle := Vector2.ZERO
	var abreast: int = 0
	for p in out:
		if front - p.dot(ahead) <= Unit.REFORM_SETTLE_EPS:
			middle += p
			abreast += 1
	for i in range(count):
		out[i] -= middle / float(abreast)
	return out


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
				+ ceili(timeout_sec * Engine.physics_ticks_per_second)
