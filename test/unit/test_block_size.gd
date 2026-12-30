extends GutTest
## A unit's block size (BlockSize) is what the unit's own two measures give, worked out once for a unit of
## the far tier until its shape changes.


func _unit(far: bool, cavalry: bool = false, men: int = 100) -> Unit:
	var u := Unit.new()
	u.max_soldiers = men
	u.is_cavalry = cavalry
	u.file_major_reform_mode = Unit.ReformMode.FILE_MAJOR   # as the battle spawns its foot
	add_child_autofree(u)
	u.set_physics_process(false)
	if far:
		TierTransition.demote(u)
	return u


func _assert_right(u: Unit, what: String) -> void:
	var size: BlockSize = BlockSize.of(u)
	assert_eq(size.extent, u.soldier_block_extent(), what)
	assert_eq(size.half, u.soldier_block_half_extents(), what)


func test_the_size_is_the_units_own_whatever_changes_its_shape() -> void:
	for far in [false, true]:
		for cavalry in [false, true]:
			var u: Unit = _unit(far, cavalry)
			var what: String = "far %s, horse %s: " % [far, cavalry]
			_assert_right(u, what + "as it stands")
			u.soldiers = 63
			_assert_right(u, what + "men lost")
			u.frontage_override = 7
			_assert_right(u, what + "a narrower front")
			u.frontage_anchor_offset = 25.0
			_assert_right(u, what + "standing off its centre")
			u.set_formation(Unit.FORMATION_TIGHT)
			_assert_right(u, what + "close order")
			u.set_formation(Unit.FORMATION_SQUARE)
			_assert_right(u, what + "a square")


func test_a_far_unit_is_measured_once_until_its_shape_changes() -> void:
	var u: Unit = _unit(true)
	var first: BlockSize = BlockSize.of(u)
	var before: int = u._formation_slots_call_count
	u.position += Vector2(300, 40)
	u.facing = Vector2.LEFT
	assert_same(BlockSize.of(u), first, "neither a march nor a turn changes its shape")
	assert_eq(u._formation_slots_call_count, before)
	u.soldiers -= 1
	assert_not_same(BlockSize.of(u), first, "a man lost does")


func test_a_far_unit_is_measured_again_when_its_men_change_file() -> void:
	var u: Unit = _unit(true)
	_assert_right(u, "as dealt")
	var before: Vector2 = BlockSize.of(u).half
	for i in 5:
		u._sim_soldier_file[i] = 1   # in place, so the array is the same one
	_assert_right(u, "one file five men deeper")
	assert_gt(BlockSize.of(u).half.y, before.y, "the block reaches deeper")


func test_a_near_unit_is_measured_each_time() -> void:
	var u: Unit = _unit(false)
	var first: BlockSize = BlockSize.of(u)
	var before: int = u._formation_slots_call_count
	assert_not_same(BlockSize.of(u), first)
	assert_eq(u._formation_slots_call_count, before + 1, "by one laying-out of its places")
