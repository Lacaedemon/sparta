extends "res://test/helpers/river_case.gd"
## Rivers whose water runs (River.current, Wading.footing): how hard it is to walk in them, how deep a man or a
## horse keeps his feet, and where a block sent over goes when its nearest ford runs too fast for it.

const WU := 20.0   # world units in a metre
const ENTRY := {"rect": [0, 300, 1100, 200], "flow": "x", "depth_m": 1.9, "bank_rise_m": 0.2, "bank_run_m": 0.5,
		"shelf_m": 4.3, "fords": [{"from": 200, "to": 400, "depth_m": 1.0}, {"from": 700, "to": 900, "depth_m": 0.5}]}


func _map(over: Dictionary = {}) -> River:
	return RiverMap.parse([ENTRY.merged(over, true)])["rivers"][0]


func _man(load: float = 0.0) -> Dictionary:
	return Wading.body(false, 75.0, load)


func _horse() -> Dictionary:
	return Wading.body(true, 450.0, 75.0)


func test_the_water_runs_along_the_river_and_stands_still_on_the_bank() -> void:
	var river: River = _map({"current_mps": 1.5})
	assert_eq(river.current_at(Vector2(300, 400)), Vector2(1.5 * WU, 0.0), "in the ford")
	assert_eq(river.current_at(Vector2(300, 305)), Vector2.ZERO, "on the bank")
	assert_eq(river.current_at(Vector2(300, 100)), Vector2.ZERO, "away from the river")
	assert_eq(_map({"current_mps": -1.5, "flow": "y", "rect": [300, 0, 200, 1100]}).current_at(Vector2(400, 300)),
			Vector2(0.0, -1.5 * WU), "up the map")
	assert_eq(_map().current_at(Vector2(300, 400)), Vector2.ZERO, "a map that names no current")


func test_a_ford_may_run_at_a_pace_of_its_own() -> void:
	var river: River = _map({"current_mps": 0.5, "fords": [{"from": 200, "to": 400, "depth_m": 1.0, "current_mps": 2.0}]})
	assert_eq(river.current_at(Vector2(300, 400)).x, 2.0 * WU, "in the ford")
	assert_eq(river.current_at(Vector2(600, 400)).x, 0.5 * WU, "beside it")


func test_a_current_that_is_no_number_is_refused() -> void:
	assert_true(RiverMap.parse([ENTRY.merged({"current_mps": "fast"}, true)]).has("error"), "a river's")
	assert_true(RiverMap.parse([ENTRY.merged({"fords": [{"from": 1, "to": 2, "depth_m": 0.5, "current_mps": null}]}, true)])
			.has("error"), "a ford's")


func test_the_fastest_water_counts_where_rivers_meet() -> void:
	var ground := GroundField.new(GroundTypes.ground("open"))
	ground.rivers.assign([_map({"current_mps": 0.5}), _map({"current_mps": 1.5}), _map()])
	assert_eq(ground.river_current_at(Vector2(300, 400)), Vector2(1.5 * WU, 0.0))


## Depth times speed at which adults in tanks lost their feet: 0.6 to 2.1 m^2/s over three series of tests (Australian
## Rainfall and Runoff, people and vehicle stability).
func test_a_man_loses_his_feet_where_men_in_tanks_did() -> void:
	for depth in [0.5, 0.8, 1.0, 1.2]:
		var speed: float = 0.0
		while Wading.footing(_man(), depth * WU, speed * WU) > 0.0:
			speed += 0.01
		assert_between(depth * speed, 0.6, 2.1, "in %.1f m of water, at %.2f m/s" % [depth, speed])
		gut.p("%.1f m: %.2f m/s, %.2f m2/s; a horse %s" % [depth, speed, depth * speed, Wading.footing(_horse(), depth * WU, speed * WU)])


func test_a_horse_and_a_man_in_armour_stand_where_a_man_without_it_does_not() -> void:
	assert_eq(Wading.footing(_man(), 1.0 * WU, 1.2 * WU), 0.0, "carried off")
	assert_gt(Wading.footing(_man(25.0), 1.0 * WU, 1.2 * WU), 0.0, "in armour")
	assert_gt(Wading.footing(_horse(), 1.0 * WU, 1.2 * WU), 0.3, "on a horse")


func test_still_water_leaves_the_grip_it_did() -> void:
	assert_eq(Wading.footing(_man(), 1.0 * WU, 0.0), Wading.grip(_man(), 1.0 * WU))
	assert_eq(Wading.footing(_man(), 0.0, 2.0 * WU), 1.0, "and dry ground all of it")


func test_he_stands_as_deep_as_his_feet_hold() -> void:
	assert_eq(Wading.stands_to(_man(), 0.2 * WU, 1.22 * WU), 1.22 * WU, "slow water: as deep as he will wade")
	var deep: float = Wading.stands_to(_man(), 1.5 * WU, 1.22 * WU)
	assert_gt(Wading.footing(_man(), deep - 0.01, 1.5 * WU), 0.0, "just short of it")
	assert_eq(Wading.footing(_man(), deep + 0.01, 1.5 * WU), 0.0, "just past it")


func test_a_current_across_his_way_or_against_it_slows_him_and_one_behind_him_helps() -> void:
	var still: float = Wading.pace_share(_man(), 0.6 * WU, 0.0, 1.35 * WU)
	var tiny: float = Wading.pace_share(_man(), 0.6 * WU, 0.0, 1.35 * WU, Vector2(0.0, 0.0001))
	assert_almost_eq(tiny, still, 0.0001, "hardly any is as none")
	var across: float = Wading.pace_share(_man(), 0.6 * WU, 0.0, 1.35 * WU, Vector2(0.0, WU))
	var against: float = Wading.pace_share(_man(), 0.6 * WU, 0.0, 1.35 * WU, Vector2(-WU, 0.0))
	var behind: float = Wading.pace_share(_man(), 0.6 * WU, 0.0, 1.35 * WU, Vector2(WU, 0.0))
	assert_lt(across, still, "across")
	assert_lt(against, across, "against, worse")
	assert_gt(behind, still, "behind")
	assert_lte(behind, 1.0, "but never faster than on dry ground")


func test_the_effort_it_costs_is_the_pace_read_backwards() -> void:
	for stream: Vector2 in [Vector2(0.0, WU), Vector2(-WU, 0.0), Vector2(0.4 * WU, 0.3 * WU)]:
		var r: float = Wading.pace_share(_man(), 0.6 * WU, 0.0, 1.35 * WU, stream)
		assert_almost_eq(Wading.dry_pace(_man(), 0.6 * WU, 0.0, 1.35 * WU * r, stream), 1.35 * WU, 0.01, str(stream))


func test_a_swift_ford_is_closed_to_men_on_foot_and_open_to_horse() -> void:
	var river: River = _map({"current_mps": 1.3})
	assert_eq(river.crossings(1.22 * WU, _man()).size(), 1, "on foot, only the shallow one")
	assert_eq(river.crossings(1.52 * WU, _horse()).size(), 2, "mounted, both")
	assert_eq(_map().crossings(1.22 * WU, _man()).size(), 2, "on foot, both in still water")


func test_faster_water_has_whiter_ripples() -> void:
	var still: Image = RiverArt.image(_map(), 5)
	var fast: Image = RiverArt.image(_map({"current_mps": 1.5}), 5)
	var brighter: int = 0
	for x in range(0, still.get_width(), 7):
		if fast.get_pixel(x, still.get_height() / 2).v > still.get_pixel(x, still.get_height() / 2).v:
			brighter += 1
	assert_gt(brighter, still.get_width() / 14, "most of it")


## The way `spec`'s block takes to a mark straight over the river, by where it is as it goes: whether it all comes
## over, and how far down the river its middle was in midstream.
func _goes_by(spec: Dictionary, current_mps: float) -> float:
	var u: Unit = (await _start(ENTRY["fords"], [spec], 1.9, [], 77, current_mps))[0]
	_battle.enqueue_order([u.uid], Vector2(300, 680), -1)
	var midstream: float = -1.0
	var drowning: int = 0
	for t in range(6000):
		await get_tree().physics_frame
		drowning = maxi(drowning, _drowning(u) if t % 20 == 0 else 0)
		if midstream < 0.0 and u.position.y >= 400.0:
			midstream = u.position.x
		if _over(u) == u.soldiers and u.position.distance_to(Vector2(300, 680)) < 20.0:
			break
	assert_eq(_over(u), u.soldiers, "every man of it is over")
	assert_eq(drowning, 0, "and none went where the water is too much for him")
	return midstream


func test_foot_go_round_by_the_ford_they_can_stand_in() -> void:
	var foot: Dictionary = _foot(24, Vector2(300, 200)).merged({"frontage": 6})
	assert_between(await _goes_by(foot, 0.0), 200.0, 400.0, "straight over in still water")
	await after_each()
	assert_between(await _goes_by(foot, 1.3), 700.0, 900.0, "round by the shallow ford in a swift stream")


func test_horse_go_straight_over_the_swift_ford() -> void:
	var horse: Dictionary = {"team": 0, "type": "Cavalry", "x": 300, "y": 180, "count": 6, "frontage": 3, "facing": [0, 1]}
	assert_between(await _goes_by(horse, 1.3), 200.0, 400.0)
