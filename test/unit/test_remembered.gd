extends GutTest
## Answers kept for a question asked again (Remembered), and the four that keep them: where each man of a
## block has his place, his rank, the men before and behind him in his file, and who dresses on whom.

var _asked: int = 0


func _twice_each(men: PackedInt32Array, by: int) -> PackedInt32Array:
	_asked += 1
	var out := PackedInt32Array()
	for m in men:
		out.append(m * by)
	return out


func test_the_same_question_is_worked_out_once() -> void:
	var known: Dictionary = {}
	var first: PackedInt32Array = Remembered.answer(known, _twice_each, [PackedInt32Array([1, 2]), 2])
	var again: PackedInt32Array = Remembered.answer(known, _twice_each, [PackedInt32Array([1, 2]), 2])
	assert_eq(first, PackedInt32Array([2, 4]), "the answer")
	assert_eq(again, first, "the same answer again")
	assert_eq(_asked, 1, "worked out once")
	var other: PackedInt32Array = Remembered.answer(known, _twice_each, [PackedInt32Array([1, 2]), 3])
	assert_eq(other, PackedInt32Array([3, 6]), "another question has its own answer")
	assert_eq(_asked, 2, "and is worked out")


func test_an_array_written_to_after_it_was_asked_with_is_another_question() -> void:
	var known: Dictionary = {}
	var men := PackedInt32Array([1, 2])
	Remembered.answer(known, _twice_each, [men, 2])
	men[0] = 5
	var before: int = _asked
	assert_eq(Remembered.answer(known, _twice_each, [men, 2]), PackedInt32Array([10, 4]), "the men as they are now")
	assert_eq(Remembered.answer(known, _twice_each, [PackedInt32Array([1, 2]), 2]), PackedInt32Array([2, 4]),
			"and as they were")
	assert_eq(_asked - before, 1, "only the men as they are now were worked out: the first answer was kept")


func test_the_store_starts_afresh_when_it_is_full() -> void:
	var known: Dictionary = {}
	for by in range(7):
		assert_eq(Remembered.answer(known, _twice_each, [PackedInt32Array([1]), by], 3), PackedInt32Array([by]))
		assert_lt(known.size(), 4, "never more than it may hold")
	assert_eq(known.size(), 1, "three, three and the seventh")


func test_a_caller_may_write_to_his_answer() -> void:
	var files := PackedInt32Array([0, 1, 0, 1])
	var places: PackedVector2Array = UnitFormation.file_major_block_slots(files, 2, 10.0)
	var ranks: PackedInt32Array = SoldierKeepingPlan.ranks_in_index_order(files)
	var unit := Unit.new()
	autofree(unit)
	unit._sim_soldier_file = files
	var around: Array[PackedInt32Array] = SoldierFileNeighbours.compute(unit, 4, 2)
	var dressers := PackedInt32Array([-1, 0, -1, 2])
	var dressed: Dictionary = SoldierKeeping.dressed_on(dressers, 4)
	var kept: Array = [places.duplicate(), ranks.duplicate(), around.duplicate(true), dressed.duplicate(true)]
	places[0] = Vector2(99.0, 99.0)
	ranks[0] = 99
	around[0][0] = 99
	around.clear()
	dressed["start"][0] = 99
	dressed["by"][0] = 99
	dressed.clear()
	assert_eq(UnitFormation.file_major_block_slots(files, 2, 10.0), kept[0], "the places are as they were")
	assert_eq(SoldierKeepingPlan.ranks_in_index_order(files), kept[1], "the ranks")
	assert_eq(SoldierFileNeighbours.compute(unit, 4, 2), kept[2], "the men before and behind each")
	assert_eq(SoldierKeeping.dressed_on(dressers, 4), kept[3], "and who dresses on whom")


func test_a_block_that_loses_a_man_or_is_dealt_anew_gets_new_answers() -> void:
	var unit := Unit.new()
	autofree(unit)
	var rng := RandomNumberGenerator.new()
	rng.seed = 2491
	for round in range(40):
		var n: int = rng.randi_range(1, 12)
		var wide: int = rng.randi_range(1, 4)
		var files := PackedInt32Array()
		var ranks := PackedInt32Array()
		for i in range(n):
			files.append(rng.randi_range(0, wide - 1))
			ranks.append(rng.randi_range(0, 3))
		if round % 2 == 0:
			ranks.clear()   # a block whose ranks were never dealt
		unit._sim_soldier_file = files
		unit._sim_soldier_rank = ranks
		var pitch: float = rng.randf_range(5.0, 20.0)
		for twice in range(2):
			assert_eq(UnitFormation.file_major_block_slots(files, wide, pitch, 15.0, ranks),
					UnitFormation._lay_by_file(files, wide, pitch, 15.0, ranks))
			assert_eq(SoldierKeepingPlan.ranks_in_index_order(files), SoldierKeepingPlan._rank_by_index(files))
			assert_eq(SoldierFileNeighbours.compute(unit, n, wide),
					SoldierFileNeighbours._before_and_behind(n, wide, files, ranks))
			assert_eq(SoldierKeeping.dressed_on(files, n), SoldierKeeping._file_by_dresser(files, n))
