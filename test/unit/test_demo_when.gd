extends GutTest
## A clip check's verdict says at which tick its reading was worst and when it first went past the limit
## (tools/demo/DemoWhen.gd, stamped by DemoDefects).

const SPACING := 10.0


## A snapshot of men at `men` marching, facing `facing`.
func _snapshot(tick: int, men: Array, facing: Array = [0.0, 1.0], state: String = "MOVING") -> Dictionary:
	return {"tick": tick, "units": [{
		"uid": 1, "engaged": false, "in_enemy_contact": false, "state": state, "facing": facing,
		"formation": "NORMAL", "frontage": 4, "last_reshape_tick": -1, "anchor_held": false,
		"soldiers_full": {"pos": men, "slots": men},
		"motion_ref": {"formation_spacing": SPACING, "soldier_body_radius": SPACING * 0.5,
				"walk_speed": 34.0, "jog_speed": 64.0, "move_speed": 126.0, "pivot_radius": 56.0,
				"turn_rate": PI, "back_speed_fraction": 0.5, "slot_grid": {"front": [0.0, -1.0]}},
	}]}


## Where man `i` of a block ten files wide stands.
func _place(i: int) -> Array:
	return [(i % 10) * SPACING, floori(i / 10.0) * SPACING]


func _verdict(snaps: Array, metric: String) -> Dictionary:
	for v in DemoDefects.analyze(snaps)["verdicts"]:
		if v["metric"] == metric:
			return v
	return {}


func test_a_floor_names_its_least_reading_and_the_first_below_it() -> void:
	var snaps: Array = []
	for gap in [10.0, 2.0, 1.0, 10.0]:
		snaps.append(_snapshot(snaps.size() * 60, [[0.0, 0.0], [gap, 0.0], [30.0, 0.0]]))
	var overlap: Dictionary = _verdict(snaps, "overlap")
	assert_false(bool(overlap["pass"]), "setup: two men stand in one another")
	assert_eq(int(overlap["worst_tick"]), 120, "closest at the third sample")
	assert_eq(int(overlap["first_tick"]), 60, "too close from the second")
	assert_string_contains(DemoDefects.verdict_line(overlap), " worst_tick=120 first_tick=60",
			"and the printed line says both")


func test_a_reading_within_its_limit_names_only_its_worst() -> void:
	var snaps: Array = []
	for gap in [10.0, 9.0, 9.5]:
		snaps.append(_snapshot(snaps.size() * 60, [[0.0, 0.0], [gap, 0.0], [30.0, 0.0]]))
	var overlap: Dictionary = _verdict(snaps, "overlap")
	assert_true(bool(overlap["pass"]), "setup: nobody is too close")
	assert_eq(int(overlap["worst_tick"]), 60)
	assert_false(overlap.has("first_tick"), "it was never past the limit")


func test_speed_names_the_end_of_its_fastest_interval() -> void:
	var snaps: Array = []
	var y := 0.0
	for speed in [0.0, 100.0, 200.0, 300.0, 100.0]:
		y += speed / 6.0
		snaps.append(_snapshot(snaps.size() * 10, [[0.0, y], [10.0, y]]))
	var speed_read: Dictionary = _verdict(snaps, "superphysical_speed")
	assert_false(bool(speed_read["pass"]), "setup: two intervals in a row too fast")
	assert_eq(int(speed_read["worst_tick"]), 30)
	assert_eq(int(speed_read["first_tick"]), 20)


func test_facing_counts_name_the_flip_that_made_the_most() -> void:
	var snaps: Array = []
	for i in range(12):
		var a: float = deg_to_rad(30.0) if i % 2 == 1 and i < 8 else 0.0
		snaps.append(_snapshot(i * 2, [[0.0, 0.0], [10.0, 0.0]], [cos(a), sin(a)]))
	# Seven steps to and fro from tick 2 to tick 14 and one back at tick 16: a flip at each after the first.
	for metric in ["facing_whipsaw", "facing_flutter"]:
		var turns: Dictionary = _verdict(snaps, metric)
		assert_false(bool(turns["pass"]), "setup: %s" % metric)
		assert_eq(int(turns["worst"]), 7, metric)
		assert_eq(int(turns["worst_tick"]), 16, "%s: the last flip" % metric)
		assert_eq(int(turns["first_tick"]), 4 + 2 * int(turns["threshold"]),
				"%s: the flip after the most allowed" % metric)


func test_routes_name_the_interval_the_men_crossed_in() -> void:
	# The block stands for 120 ticks, then four men of its front ranks change places in a second.
	var snaps: Array = []
	for t in range(0, 361, 10):
		var men: Array = []
		for i in range(40):
			men.append(_place(i))
		for trade: Array in [[0, 11], [11, 0], [1, 10], [10, 1]]:
			var done: float = clampf((t - 120) / 60.0, 0.0, 1.0)
			var from: Array = _place(trade[0])
			var to: Array = _place(trade[1])
			men[trade[0]] = [lerpf(from[0], to[0], done), lerpf(from[1], to[1], done)]
		snaps.append(_snapshot(t, men))
	var routes: Dictionary = _verdict(snaps, "path_crossing")
	assert_gt(float(routes["worst"]), 0.0, "setup: they cross")
	assert_eq(int(routes["worst_tick"]), 180, "the second they crossed in ends at tick 180")


func test_men_crossing_a_few_at_a_time_name_the_window_that_added_up() -> void:
	var raised: Array = []
	var met: Array = [{0: 0, 1: 0}, {2: 0, 3: 0}, {}, {4: 0, 5: 0}]
	var share: float = DemoRouteWindows.spread(met, [0, 1, 2, 3, 4], [0, 60, 120, 180, 240], {0: 20},
			DemoRouteWindows.SPREAD_SECONDS, 60.0, raised)
	assert_almost_eq(share, 0.2, 0.0001, "setup: four men beyond the worst window")
	assert_eq(raised, [[120, 0.1], [240, 0.2]], "each window that raised it, by its last tick")


func test_a_stalled_drill_names_the_tick_men_were_out_of_place() -> void:
	var men: Array = [[0.0, 0.0], [0.0, 40.0]]
	var drill: Dictionary = {"leaders": [-1, 0], "offsets": [[0.0, 0.0], [0.0, 10.0]],
			"fronts": [[0.0, -1.0], [0.0, -1.0]]}
	var read: Array = []
	DemoDrill.stalled_out_of_place([0, 60, 120], [men, men, men], [drill, drill, drill], 2.0, 1.0, 1.0, 60.0, read)
	assert_eq(read, [[60, 1, true], [120, 1, true]], "judged once it has stood a second")


func test_no_worst_moment_without_a_fault() -> void:
	var clean: Dictionary = DemoWhen.stamp({}, [[0, 0.0, false], [60, 0.0, false]])
	assert_true(clean.is_empty(), "a count of nothing has no tick")
	assert_eq(DemoWhen.note(clean), "")
