extends GutTest
## The files of a block that fell back for a ford close before it stay back till it is over (ComingOut.has_room):
## falling back sets the block's middle farther from the water, and the leader who measured the way to the ford
## from there alone took it for far enough off, brought them up again, and had them fall back anew.

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


## Sixty foot on eleven files at (480, 250), who keep on each other if `keep`, go over the only ford in a river
## 150 wu before them, 7 m wide, to (540, 760). Gives how often their files came up short of the far bank.
func _goes_over(keep: bool) -> void:
	Replay.forced_seed = 2356
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true   # set before add_child so Battle._ready reads it
	_battle.field = Rect2(0, 0, 1000, 1100)
	_battle.terrain = []
	_battle.rivers.assign(RiverMap.parse([{"rect": [0, 400, 1000, 240], "flow": "x", "depth_m": 1.8,
			"bank_rise_m": 0.3, "bank_run_m": 1.5, "shelf_m": 4.0,
			"fords": [{"from": 540, "to": 680, "depth_m": 0.7}]}])["rivers"])
	_battle.scenario = [{"team": 0, "type": "Infantry", "x": 480, "y": 250, "count": 60, "frontage": 11,
			"facing": [0, 1], "relational_keeping": keep}]
	add_child(_battle)
	for _i in range(5):
		await get_tree().physics_frame
	var u: Unit = Array(_battle._units.get_children()).filter(func(o: Node) -> bool: return o is Unit)[0]
	_battle.enqueue_order([u.uid], Vector2(540, 760), -1)
	var fell_back: int = 0
	var too_soon: int = 0
	var on: int = 11
	for _t in range(3700):
		await get_tree().physics_frame
		var now: int = u.formation_files(60)
		fell_back += int(now < on)
		too_soon += int(now > on and u.position.y < 640.0)
		on = now
		if u.current_order == null:
			break
	var who: String = "keeping on each other" if keep else "on the slot grid"
	assert_eq(fell_back, 1, "%s: the files fall back once" % who)
	assert_eq(too_soon, 0, "%s: and come up only beyond the river" % who)
	assert_lt(u.position.distance_to(Vector2(540, 760)), 10.0, "%s: the block comes to its mark" % who)


func test_files_that_fell_back_for_a_ford_stay_back_till_it_is_passed() -> void:
	await _goes_over(true)
	await after_each()
	await _goes_over(false)
