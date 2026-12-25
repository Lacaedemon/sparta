class_name FiledMen
extends RefCounted
## One unit's living men as the units began to act this tick, filed for reading who stands in whose
## reach (ManReach): where each stood, who of them a foe reads, and the box they filled.

## Where every man stood, by his index in the unit, dead men included.
var at: PackedVector2Array
## The living men's indices, in order.
var living := PackedInt32Array()
## The bit each man of the unit sets on a foe man he stands in reach of
## (ManContact.ROUTED_IN_REACH or ManContact.HELD), 0 for one no foe reads: a dead man, and a routed
## man who only runs.
var sets := PackedByteArray()
## The box the living men fill.
var box := Rect2()
## The box the men a foe reads fill.
var read_box := Rect2()
## Each man's weapon reach and body radius, in wu.
var reach: float
var radius: float


## File `u`'s living men. A routed man who only runs (SoldierBreakOut.fights) is read by no one, as
## SoldierTouch files him: brushing past, he holds no one in a fight.
func _init(u: Unit) -> void:
	at = u._sim_soldier_pos.duplicate()
	reach = u.soldier_reach()
	radius = u.soldier_body_radius()
	# TODO(#1996): a man holds a routed man by what he does, not by his regiment's state.
	var bit: int = ManContact.ROUTED_IN_REACH if u._contact_routed else ManContact.HELD
	sets.resize(at.size())
	sets.fill(0)
	var hp: PackedFloat32Array = u._sim_soldier_hp
	for i in range(at.size()):
		if i >= hp.size() or hp[i] > 0.0:
			box = Rect2(at[i], Vector2.ZERO) if living.is_empty() else box.expand(at[i])
			living.append(i)
			sets[i] = bit
	read_box = box
	if not u._contact_routed:
		return
	var grown: Array[Rect2] = GrownRock.grown_rock(u) \
			if u.cornered == SoldierBreakOut.Mode.CUT else ([] as Array[Rect2])
	for i in living:
		if not SoldierBreakOut.fights(u, i, SoldierFlight.way_of(u, i), grown):
			sets[i] = 0
	var first: bool = true
	for i in living:
		if sets[i] != 0:
			read_box = Rect2(at[i], Vector2.ZERO) if first else read_box.expand(at[i])
			first = false


## The living men inside `within`, as (their place along `axis`, their index), sorted along it.
func along(axis: int, within: Rect2) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in living:
		if within.has_point(at[i]):
			out.append(Vector2(at[i][axis], i))
	out.sort()
	return out
