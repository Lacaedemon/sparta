class_name NeighboursCells
## The file and rank of each man's place in a block, as the change of places reads them
## (NeighboursTrade).


## [files, ranks] of the `n` men of `unit`, a PackedInt32Array each: the dealt ones for a block that
## keeps its files (`by_file`, Unit._sim_soldier_file and _sim_soldier_rank; in one that stands
## with nothing to do or waits its turn at a ford the ranks its men stand in, dealt or not), or else the
## file and rank of each man's cell of the grid his place lies on (Unit._sim_soldier_square_slot in a square,
## Unit._sim_soldier_row_slot otherwise).
static func of(unit: Unit, n: int, by_file: bool) -> Array:
	if by_file:
		return [unit._sim_soldier_file,
				unit.soldier_ranks(n) if OnHisWay.stands_about(unit) else unit._sim_soldier_rank]
	var wide: int = unit.formation_files(n)
	var files := PackedInt32Array()
	var ranks := PackedInt32Array()
	for cell in (unit._sim_soldier_square_slot if unit.in_square() else unit._sim_soldier_row_slot):
		files.append(cell % wide)
		ranks.append(cell / wide)
	return [files, ranks]
