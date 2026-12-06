class_name SoldierOffPlace
extends RefCounted
## Which men of a block are walking back to their places, for the standoff's contact band
## (SoldierBodies._standoff_pairs): a living, unbroken man farther than a distance off his slot and
## not in the press of a fight (SoldierPress). Each man is read when a pair of his asks for him, and
## the answer is kept for the rest of the pass, so the men no pair asks about cost nothing.

var _unit: Unit = null
var _slots := PackedVector2Array()
var _off_sq: float = 0.0
var _reach: float = 0.0
var _every: bool = false
var _known := PackedByteArray()   # per man: 0 not yet read, 1 off his place, 2 not


## The first `n` men of `unit` farther than sqrt(`off_sq`) off their slots in `slots`.
static func reading(unit: Unit, n: int, slots: PackedVector2Array, off_sq: float) -> SoldierOffPlace:
	var out := SoldierOffPlace.new()
	out._unit = unit
	out._slots = slots
	out._off_sq = off_sq
	out._reach = unit.soldier_reach()
	out._known.resize(mini(n, slots.size()))
	return out


## Every man off his place: men who run free of any slot (SoldierBodies.standoff_free).
static func every_man() -> SoldierOffPlace:
	var out := SoldierOffPlace.new()
	out._every = true
	return out


## Whether man `i` is off his place.
func is_off(i: int) -> bool:
	if _every:
		return true
	if i >= _known.size():
		return false
	var known: int = _known[i]
	if known == 0:
		known = 1 if far_off(i) and not SoldierPress.pressed(_unit, i, _reach) else 2
		_known[i] = known
	return known == 1


## Whether man `i` lives, holds formation and stands farther than the distance off his slot, before
## the press is read.
func far_off(i: int) -> bool:
	if i >= _known.size():
		return false
	if (i < _unit._sim_soldier_hp.size() and _unit._sim_soldier_hp[i] <= 0.0) \
			or _unit.is_soldier_broken(i):
		return false
	return _unit._sim_soldier_pos[i].distance_squared_to(_slots[i]) > _off_sq


## Whether any man is far off his slot (far_off).
func any_far_off() -> bool:
	for i in range(_known.size()):
		if far_off(i):
			return true
	return false
