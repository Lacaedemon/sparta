extends GutTest
## A unit keeps the plan of whom its men keep on (SoldierKeepingPlan.of) for as long as what it was
## worked out from stays the same, and no longer.

const MEN := 12

var _unit: Unit


func before_each() -> void:
	_unit = Unit.new()
	_unit.max_soldiers = MEN
	_unit.frontage_override = 4
	add_child_autofree(_unit)
	_unit.seed_sim_soldiers()
	for i in range(MEN):
		_unit._sim_soldier_file[i] = i % 4
	_unit.write_down_ranks()


func _worked_out_afresh() -> Dictionary:
	return SoldierKeepingPlan.plan(_unit._sim_soldier_file.slice(0, MEN), _unit.soldier_ranks(MEN),
			_unit.keep_guide_file, GuideFlank.about(_unit))


## The plan is worked out again once `change` has been made, and comes out otherwise.
func _assert_seen(what: String, change: Callable) -> void:
	var before: Dictionary = SoldierKeepingPlan.of(_unit, MEN)
	change.call()
	var after: Dictionary = SoldierKeepingPlan.of(_unit, MEN)
	assert_ne(after, before, "%s changes the plan" % what)
	assert_eq(after, _worked_out_afresh(), what)


func test_a_change_of_files_is_seen() -> void:
	_assert_seen("two men changing files", func() -> void:
		_unit._sim_soldier_file[0] = 1
		_unit._sim_soldier_file[1] = 0)


func test_a_change_of_ranks_is_seen() -> void:
	_assert_seen("two men changing ranks", func() -> void:
		_unit._sim_soldier_rank[0] = 1
		_unit._sim_soldier_rank[4] = 0)


func test_a_new_guide_is_seen() -> void:
	_assert_seen("another file's leader being guide", func() -> void: _unit.keep_guide_file = 1)


func test_an_about_face_is_seen() -> void:
	_assert_seen("the men facing about", func() -> void: _unit._turned_aside = PI)


func test_a_caller_may_change_what_it_is_given() -> void:
	var given: Dictionary = SoldierKeepingPlan.of(_unit, MEN)
	given["leaders"][5] = 9
	given["places"] = PackedVector2Array()
	assert_eq(SoldierKeepingPlan.of(_unit, MEN), _worked_out_afresh())
