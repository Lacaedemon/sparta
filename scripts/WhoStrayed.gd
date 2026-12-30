class_name WhoStrayed
extends RefCounted
## Who of a block's men the fight has left out of their places, besides those it already knows went in on
## the foe: the men a charge threw back, and those whom the blows led along the front. And whom the rest form on.


## Marks (1) in `unit._off_his_place`, as its men begin to form again, each man who stands farther than a
## man's breadth plus the room between two files from where most of the men stand in theirs: against
## the middle one of the men's own offsets, so that a few thrown far do not make the rest look astray.
static func mark(unit: Unit) -> void:
	var slots: PackedVector2Array = unit.soldier_world_slots(unit.soldiers, false)
	var n: int = slots.size()
	if unit._off_his_place.size() != n or unit._sim_soldier_pos.size() != n:
		return
	var across := PackedFloat32Array()
	var deep := PackedFloat32Array()
	for i in range(n):
		across.append(unit._sim_soldier_pos[i].x - slots[i].x)
		deep.append(unit._sim_soldier_pos[i].y - slots[i].y)
	across.sort()
	deep.sort()
	var most := Vector2(across[n >> 1], deep[n >> 1])
	for i in range(n):
		if (unit._sim_soldier_pos[i] - slots[i]).distance_to(most) > unit.file_pitch_wu():
			unit._off_his_place[i] = 1


## The man who leads the middle one of the files that `unit`'s first `n` men stand in, or the nearest to
## it whose leader kept his place, if any did.
static func middle_leader(unit: Unit, n: int) -> int:
	var ranks: PackedInt32Array = unit.soldier_ranks(n)
	var leads: Dictionary = {}   # file to the man who goes first in it
	for i in range(n):
		var f: int = unit._sim_soldier_file[i]
		if not leads.has(f) or ranks[i] < ranks[leads[f]]:
			leads[f] = i
	var in_line: Array = leads.keys()
	in_line.sort()
	var middle: int = in_line[in_line.size() >> 1]
	var stood: Dictionary = {}
	for f: int in leads:
		if leads[f] < unit._off_his_place.size() and unit._off_his_place[leads[f]] == 0:
			stood[f] = leads[f]
	return leads[middle] if stood.is_empty() else FormsAgain.nearest(stood, middle)
