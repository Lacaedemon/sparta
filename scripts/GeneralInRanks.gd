class_name GeneralInRanks
extends RefCounted
## Where in his army a general stands, in a battle whose orders travel (the map's orders.general_stands,
## one name for both sides or a list of two, team 0's first):
##
## BEHIND: behind the middle of his army as it deployed, where nobody can strike him. Onasander (The
##   General 33) wants him to keep out of the fighting.
## RIGHT: in the front rank of the unit on the right, at its right-hand end. The right was the leader's
##   place in a Spartan army (Xenophon, Constitution of the Lacedaemonians 11.9).
## CENTRE: in the front rank of the middle unit. Xenophon says of the Persians that their generals held
##   the centre, and that an order from there reaches the army in half the time (Anabasis 1.8.22).
##
## That he stands in the very first rank is our reading. There he is one of the men (Unit.general_man)
## and falls like any other. The leading man of the nearest unit then takes over at once, a simplification,
## while the news goes about among the men (NewsOfHisFall).

enum Stands { BEHIND = 0, RIGHT = 1, CENTRE = 2 }

const KEYS := {"behind": Stands.BEHIND, "right": Stands.RIGHT, "centre": Stands.CENTRE}   # in a map file
const LABELS := {
	Stands.BEHIND: "Behind his line",
	Stands.RIGHT: "In the ranks, on the right",
	Stands.CENTRE: "In the ranks, in the centre",
}
## Units whose front ranks are this near to level with each other stand in one line. An estimate.
const ONE_LINE := 10.0 * WorldScale.WU_PER_M


## Where each side's general stands, team 0's first, from a map's `value`; empty if that is no such thing.
static func of_map(value) -> Array:
	var names: Array = value if value is Array else [value, value]
	return names.map(func(n) -> int: return KEYS[n]) if names.size() == 2 and KEYS.has_all(names) else []


## `sides`, where each side's general stands, as a map has it: one name when both stand alike.
static func to_map(sides: Array) -> Variant:
	var names: Array = sides.map(func(stands: int) -> String: return str(KEYS.find_key(stands)))
	return names[0] if names[0] == names[1] else names


## Seat the general of `units`, one side's, as the battle opens: in the unit that `stands` asks for.
static func seat(units: Array, stands: int, one_line: float = ONE_LINE) -> void:
	if stands == Stands.BEHIND or units.is_empty() or units.any(func(u: Unit) -> bool: return u.is_general):
		return
	var front := Vector2.ZERO
	for u: Unit in units:
		front += u.facing
	front = front.normalized()
	var places := PackedVector2Array()   # the middle of each unit's front rank
	for u: Unit in units:
		places.append(u.position + front * FormationTier.support_reach(
				u._formation_local_half_extents(), u.soldier_block_world_angle(), front))
	units[_pick(places, front, stands, one_line)].is_general = true


## See to the general of `units`, a whole side, who was last at `last`. If he has fallen, returns the unit
## whose leading man takes over, else null.
static func keep(units: Array, stands: int, last: Vector2) -> Unit:
	if stands == Stands.BEHIND or units.is_empty():
		return null
	var heir: Unit = null
	for u: Unit in units:
		if u.is_general:
			_find_man(u, stands)
			return null
		if u.state != Unit.State.ROUTING and (heir == null \
				or u.position.distance_squared_to(last) < heir.position.distance_squared_to(last)):
			heir = u
	if heir != null:
		heir.is_general = true
		_find_man(heir, stands)
	return heir


## Where the general with `unit` stands: on his own feet, or at the unit's place while its men are not out.
static func place(unit: Unit) -> Vector2:
	var i: int = unit.general_man
	return unit._sim_soldier_pos[i] if 0 <= i and i < unit._sim_soldier_pos.size() else unit.position


## Man `i` of `unit` has fallen: those after him are counted one lower.
static func reaped(unit: Unit, i: int) -> void:
	if i == unit.general_man:
		unit.general_man = -1
		unit.is_general = false
	elif i < unit.general_man:
		unit.general_man -= 1


static func _find_man(unit: Unit, stands: int) -> void:
	var out: bool = unit.general_man >= 0 and unit.general_man < unit._sim_soldier_pos.size()
	if not out and not unit._sim_soldier_pos.is_empty():
		unit.general_man = _pick(unit._sim_soldier_pos, unit.facing, stands, unit.soldier_body_radius())


## Of `places` within `level` of the foremost along `front`, the one farthest to the right, or nearest the
## middle of them all.
static func _pick(places: PackedVector2Array, front: Vector2, stands: int, level: float) -> int:
	var right: Vector2 = front.rotated(PI / 2.0)
	var middle := 0.0
	var foremost: float = -INF
	for at in places:
		middle += at.dot(right) / places.size()
		foremost = maxf(foremost, at.dot(front))
	var best: int = 0
	var best_score: float = -INF
	for i in places.size():
		var along: float = places[i].dot(right)
		var score: float = along if stands == Stands.RIGHT else -absf(along - middle)
		if places[i].dot(front) >= foremost - level and score > best_score:
			best = i
			best_score = score
	return best
