extends GutTest
## The same battle plays out the same whenever it is begun: between two physics steps, as the game
## begins one, or inside a step, as a test that has just awaited one does, and whatever battles were
## fought before it in the same process.

const TICKS: int = 90

var _battle: Node = null


func after_each() -> void:
	get_tree().paused = false
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


## Fight a small battle for TICKS ticks, and hash every man after each. It is begun after `begin`, a
## signal of the tree, and `paused` until then if asked.
func _fight(begin: Signal, paused: bool = false) -> Array[String]:
	await begin
	Replay.forced_seed = 2094
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.scenario = [
		{"team": 0, "type": "Spearmen", "x": 610, "y": 430, "count": 32},
		{"team": 1, "type": "Archers", "x": 640, "y": 520, "count": 24},
		{"team": 1, "type": "Cavalry", "x": 820, "y": 470, "count": 12},
	]
	get_tree().paused = paused
	add_child(_battle)
	if paused:
		await begin
		get_tree().paused = false
	var out: Array[String] = []
	while out.size() < TICKS:
		await get_tree().physics_frame
		if _battle.current_tick() > out.size():
			out.append(DemoStateHash.full_tick_hash(get_tree(), Replay.rng.state))
	_battle.free()
	_battle = null
	return out


func test_a_battle_plays_out_the_same_whenever_it_is_begun() -> void:
	var between: Array[String] = await _fight(get_tree().process_frame)
	assert_eq(between.size(), TICKS, "the battle ran")
	assert_ne(between[0], between[TICKS - 1], "and its men moved")
	assert_eq(await _fight(get_tree().physics_frame), between, "begun inside a step")
	assert_eq(await _fight(get_tree().physics_frame, true), between, "unpaused inside a step")
	assert_eq(await _fight(get_tree().process_frame), between, "begun after three others")
