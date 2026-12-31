extends GutTest
## A dump of the battle's state leaves every unit as it found it, also when its men's places are due
## to be given out again: who stands where is settled by the battle's own tick, never by a dump.

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


## A block of 60 of `type` on open ground, its battle ten frames old.
func _stage(type: String, formation: int, loadout: Dictionary = {}) -> Unit:
	Replay.forced_seed = 2166
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.terrain = []
	var entry := {"team": 0, "type": type, "x": 500.0, "y": 300.0, "count": 60,
			"facing": [0, 1], "formation": formation}
	entry.merge(loadout)
	_battle.scenario = [entry]
	add_child(_battle)
	for _i in range(10):
		await get_tree().physics_frame
	return _battle._units.get_child(0)


## Every script variable of `u` by name, deep-copied so a write into an array in place shows.
func _script_vars(u: Unit) -> Dictionary:
	var out: Dictionary = {}
	for p in u.get_property_list():
		if not (p["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE):
			continue
		var v: Variant = u.get(p["name"])
		if typeof(v) == TYPE_ARRAY or typeof(v) == TYPE_DICTIONARY:
			v = v.duplicate(true)
		elif typeof(v) >= TYPE_PACKED_BYTE_ARRAY:
			v = v.duplicate()
		out[p["name"]] = v
	return out


## Assert that a dump leaves `u` as it was, and that a read of its places without the put-back changes
## `field`, so that there was something to put back.
func _assert_a_dump_leaves(u: Unit, field: String, when: String) -> void:
	var before: Dictionary = _script_vars(u)
	DemoState.build_snapshot(get_tree(), 0, {}, 1.0, true)
	var after: Dictionary = _script_vars(u)
	var changed: Array = []
	for name_of in before:
		if before[name_of] != after[name_of]:
			changed.append(name_of)
	assert_eq(changed, [], "%s: the dump changed nothing" % when)
	u.formation_slots(u.soldiers)
	assert_ne(u.get(field), before[field], "%s: a bare read gives the places out" % when)


func test_a_dump_gives_out_no_files_after_a_casualty_or_a_new_front() -> void:
	var u: Unit = await _stage("Spearmen", Unit.FORMATION_NORMAL)
	assert_true(u._effective_file_major_reform(), "precondition: a block that keeps its files")
	u.soldiers -= 3
	_assert_a_dump_leaves(u, "_sim_soldier_file", "three men fallen")
	u.frontage_override = u.formation_files(u.soldiers) - 2
	_assert_a_dump_leaves(u, "_sim_soldier_file", "a narrower front")


func test_a_dump_gives_out_no_files_after_a_restore() -> void:
	var u: Unit = await _stage("Spearmen", Unit.FORMATION_NORMAL)
	u.apply_snapshot_dict(u.to_snapshot_dict())
	u._file_assignment_files = -1
	_assert_a_dump_leaves(u, "_file_assignment_files", "restored")


func test_a_dump_gives_out_no_places_in_a_square() -> void:
	var u: Unit = await _stage("Spearmen", Unit.FORMATION_SQUARE)
	assert_true(u.in_square(), "precondition: a square")
	u.soldiers -= 3
	_assert_a_dump_leaves(u, "_sim_soldier_square_slot", "three men of a square fallen")


func test_a_dump_gives_out_no_places_in_a_block_that_reforms_by_ranks() -> void:
	var u: Unit = await _stage("Spearmen", Unit.FORMATION_NORMAL)
	u.file_major_reform = false
	assert_false(u._effective_file_major_reform(), "precondition: a block that keeps no files")
	u.frontage_override = u.formation_files(u.soldiers) - 2
	_assert_a_dump_leaves(u, "_row_layout_files", "a narrower front, by ranks")


## The one object a read writes into, and a deal that a read ends or begins.
func test_a_deal_of_places_under_way_is_put_back() -> void:
	var u: Unit = await _stage("Spearmen", Unit.FORMATION_NORMAL)
	var deal := DealUnderWay.new(u._sim_soldier_pos, u._sim_soldier_file, u._sim_soldier_rank,
			u.file_pitch_wu(), u.rank_pitch_wu())
	u._deal_under_way = deal
	var due: bool = deal.due
	var kept: Dictionary = DemoPutBack.take(u)
	deal.due = not due
	u._deal_under_way = null
	DemoPutBack.put_back(u, kept)
	assert_same(u._deal_under_way, deal, "the deal is under way again")
	assert_eq(deal.due, due, "and as due as it was")
