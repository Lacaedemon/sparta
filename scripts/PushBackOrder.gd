class_name PushBackOrder
extends RefCounted
## What the units' own order tells the crowd: whom each man follows in his file, and which units'
## men pass through each other.

const Crowd = preload("res://scripts/PushBackCrowd.gd")


## Each man of `u` (`n` men, the first at crowd index `first`) knows his file leader (Crowd.leader):
## the man of his file one rank ahead of him, as each man of a file knows the man he stands behind.
## In the line his file and rank are dealt (Unit._sim_soldier_file, _sim_soldier_rank); in the square
## they are those of his cell in its rank-major grid (Unit._sim_soldier_square_slot,
## UnitFormation.square_files). A unit that deals neither leaves every leader -1.
static func _set_leaders(c: Crowd, u: Unit, n: int, first: int) -> void:
	var fr: Array[Vector2i] = []   # each man's (file, rank) in his unit's order
	if u.in_square() and u._sim_soldier_square_slot.size() == n:
		var files: int = UnitFormation.square_files(n)
		for i in range(n):
			var cell: int = u._sim_soldier_square_slot[i]
			fr.append(Vector2i(cell % files, cell / files))
	elif u._sim_soldier_file.size() == n and u._sim_soldier_rank.size() == n:
		for i in range(n):
			fr.append(Vector2i(u._sim_soldier_file[i], u._sim_soldier_rank[i]))
	else:
		return
	var at := {}   # Vector2i(file, rank) -> the man of that file and rank
	for i in range(n):
		at[fr[i]] = i
	for i in range(n):
		var ahead: int = at.get(fr[i] - Vector2i(0, 1), -1)
		if ahead >= 0:
			c.leader[first + i] = first + ahead


## Mark in `c` (Crowd.group_free) each pair of `bodies` whose men pass through each other.
## A relief pair (a live friendly_target link) passes through, as Unit._separation_exempt lets
## it in SoldierSteering; its mover-and-idle case is left out, as those men's bodies meet.
static func _free_relief(c: Crowd, bodies: Array[Unit]) -> void:
	for a in range(bodies.size()):   # group g is bodies[g]: each unit added one group, in order
		for b in range(a + 1, bodies.size()):
			if bodies[a]._friendly_target_paired_with(bodies[b]):
				c.group_free[Vector2i(a, b)] = true
