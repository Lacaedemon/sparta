extends GutTest
## Unit.explicatio_drill_fields picks the fields a demo dump puts back by name prefix. This holds
## it to what a read of the plan really writes: every script variable of the unit that a read
## changes must be one it lists, whatever the variable is called, so a cache named some other
## way fails here rather than leaving a dump with a drill moved on.

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


## A forward drill under way with men waiting in their files, the battle's own tick stopped so
## the plan is unread on the frame the test reads it.
func _stage_drill() -> Unit:
	Replay.forced_seed = 1948
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.scenario = [{"team": 0, "type": "Spearmen", "x": 1108, "y": 470, "count": 140,
			"facing": [0, 1]}]
	add_child(_battle)
	for _i in range(40):
		await get_tree().physics_frame
	var u: Unit = _battle._units.get_child(0)
	_battle.enqueue_file_double([u.uid], 1, UnitFormation.Anchor.CENTRE,
			UnitFormation.ExplicatioDrill.ALTERNATE_RANK, UnitFormation.ExplicatioSide.OUTWARD,
			UnitFormation.ExplicatioGround.LENGTHEN, DuplicatioMarch.Reading.WALK,
			ExplicatioOpening.Reading.FILES_FIRST)
	for _i in range(120):
		await get_tree().physics_frame
	get_tree().physics_frame.disconnect(_battle._on_soldier_tick)
	return u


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


## The names of the script variables that differ between two copies.
func _changed(before: Dictionary, after: Dictionary) -> Array:
	var out: Array = []
	for field in after:
		if not before.has(field) or typeof(before[field]) != typeof(after[field]) \
				or before[field] != after[field]:
			out.append(field)
	return out


## Test-only call counters (no production code reads them): a read of the plan moves them, and
## they are no drill state.
const COUNTERS: Array[String] = ["_formation_slots_call_count", "_relief_reverse_scan_count"]


## Make a read of the plan, on a frame it has not been read on, and assert each variable it
## changes, bar the counters, is one the dump puts back.
func _assert_every_write_is_listed(u: Unit, when: String) -> void:
	var listed: Dictionary = u.explicatio_drill_fields()
	var before: Dictionary = _script_vars(u)
	u._refresh_explicatio_follow(u.soldiers)
	u.soldier_world_slots(u.soldiers)
	var changed: Array = _changed(before, _script_vars(u))
	assert_false(changed.is_empty(), "%s: precondition: the read writes something" % when)
	for field in changed:
		if COUNTERS.has(field):
			continue
		assert_true(listed.has(field),
				"%s: a read of the plan wrote %s, which explicatio_drill_fields does not list"
				% [when, field])


## After a restore (the plan unread) and after the guide's whole file falls (a new guide taken
## up by the read), everything a read of the plan writes is among the fields put back.
func test_every_variable_a_plan_read_writes_is_a_drill_field() -> void:
	var u: Unit = await _stage_drill()
	u.apply_snapshot_dict(u.to_snapshot_dict())
	assert_eq(u._explicatio_follow_frame, -1, "precondition: the restore left the plan unread")
	_assert_every_write_is_listed(u, "after a restore")
	u.apply_snapshot_dict(u.to_snapshot_dict())
	var dead_file: int = u._explicatio_stand_file
	while u._sim_soldier_file.has(dead_file):
		u._sim_soldier_hp[u._sim_soldier_file.find(dead_file)] = 0.0
		SoldierMelee.reap(u, null)
	assert_eq(u._explicatio_stand_file, dead_file, "precondition: no guide taken up yet")
	_assert_every_write_is_listed(u, "the guide's file fallen")
	assert_ne(u._explicatio_stand_file, dead_file, "precondition: the read took up a guide")
	get_tree().physics_frame.connect(_battle._on_soldier_tick)
