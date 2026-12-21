class_name PushBackOrder
extends RefCounted
## What the units' own order tells the crowd: whom each man follows in his file, and which units'
## men pass through each other.

const Crowd = preload("res://scripts/PushBackCrowd.gd")


## Each man of `u` (`n` men, the first at crowd index `first`) knows his file leader (Crowd.leader):
## the man of his file one rank ahead of him, as each man of a file knows the man he stands behind.
## His file and rank are those of his place in his unit's order (NeighboursCells.of, as _files reads
## them): dealt, in a line that keeps its files; in the square, those of his cell in its rank-major
## grid. A row-major line, or a unit that deals neither, leaves every leader -1.
static func _set_leaders(c: Crowd, u: Unit, n: int, first: int) -> void:
	if not u.in_square() and not _by_file(u):
		return
	var cells: Array = NeighboursCells.of(u, n, _by_file(u))
	var files: PackedInt32Array = cells[0]
	var ranks: PackedInt32Array = cells[1]
	if files.size() != n or ranks.size() != n:
		return
	var at := {}   # Vector2i(file, rank) -> the man of that file and rank
	for i in range(n):
		at[Vector2i(files[i], ranks[i])] = i
	for i in range(n):
		var ahead: int = at.get(Vector2i(files[i], ranks[i] - 1), -1)
		if ahead >= 0:
			c.leader[first + i] = first + ahead


## Each man of `u`'s file in his unit's order (Crowd.file, `n` men), read off the same cells as his
## file leader (_set_leaders): the dealt file of a line that keeps its files, the file of his cell
## in the square; -1 each in a row-major line, which deals no files, and where none is dealt. The
## line's dealt files stand stale in the square, whose own cells say where each man belongs.
static func _files(u: Unit, n: int) -> PackedInt32Array:
	var files := PackedInt32Array()
	if u.in_square() or _by_file(u):
		files = NeighboursCells.of(u, n, _by_file(u))[0]
	if files.size() == n:
		return files
	var none := PackedInt32Array()
	none.resize(n)
	none.fill(-1)
	return none


## Whether `u`'s men stand in the files it dealt (NeighboursTrade reads it so): a line that keeps
## its files on a re-form.
static func _by_file(u: Unit) -> bool:
	return u._effective_file_major_reform() and not u.in_square()


## Mark in `c` (Crowd.group_free) each pair of `bodies` whose men pass through each other.
## A relief pair (a live friendly_target link) passes through, as Unit._separation_exempt lets
## it in SoldierSteering; its mover-and-idle case is left out, as those men's bodies meet.
static func _free_relief(c: Crowd, bodies: Array[Unit]) -> void:
	for a in range(bodies.size()):   # group g is bodies[g]: each unit added one group, in order
		for b in range(a + 1, bodies.size()):
			if bodies[a]._friendly_target_paired_with(bodies[b]):
				c.group_free[Vector2i(a, b)] = true
