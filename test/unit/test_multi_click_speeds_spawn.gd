extends GutTest
## The multi-click speeds clip (demos/inputs/multi-click-speeds.json) lines four cavalry
## blocks up side by side to compare their gaits. Its lanes once sat 150 wu apart while each
## block is about 340 wu wide, so the blocks spawned inside each other. This stages
## the clip's own scenario and checks that no two men of different blocks start closer than
## their two body radii (Unit.soldier_body_radius).


const DEMO_INPUT := "res://demos/inputs/multi-click-speeds.json"

var _battle: Node = null


func after_each() -> void:
	get_tree().paused = false
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


func _scenario_units() -> Array[Unit]:
	var out: Array[Unit] = []
	for u in get_tree().get_nodes_in_group("units"):
		var unit: Unit = u as Unit
		if unit != null:
			out.append(unit)
	return out


func test_no_two_blocks_spawn_inside_each_other() -> void:
	var spec: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DEMO_INPUT))
	assert_not_null(spec, "the demo input parses")
	if spec == null:
		return
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = bool(spec.get("drill", false))
	_battle.scenario = spec["scenario"]
	add_child(_battle)
	var units: Array[Unit] = _scenario_units()
	assert_eq(units.size(), (spec["scenario"] as Array).size(), "every scenario unit deployed")
	# Read each man's spawn slot before any physics tick runs: the first tick's push-back
	# would already part bodies that spawned overlapping, and hide the overlap.
	var slots: Array[PackedVector2Array] = []
	for unit in units:
		var unit_slots: PackedVector2Array = unit.soldier_world_slots(unit.soldiers)
		assert_eq(unit_slots.size(), unit.soldiers, "%s has a slot for every man" % unit.unit_name)
		slots.append(unit_slots)
	var pairs_compared: int = 0
	var worst_gap: float = INF
	var worst_pair: String = ""
	for i in range(units.size()):
		for j in range(i + 1, units.size()):
			var floor_dist: float = units[i].soldier_body_radius() + units[j].soldier_body_radius()
			for a in slots[i]:
				for b in slots[j]:
					# Gap between the two bodies: centre distance less the two radii.
					var gap: float = a.distance_to(b) - floor_dist
					pairs_compared += 1
					if gap < worst_gap:
						worst_gap = gap
						worst_pair = "%s / %s" % [units[i].unit_name, units[j].unit_name]
	assert_gt(pairs_compared, 0, "men of different blocks were compared")
	assert_true(worst_gap >= 0.0,
			"no two men of different blocks start inside each other (closest bodies: %s, gap %.2f wu)"
			% [worst_pair, worst_gap])
