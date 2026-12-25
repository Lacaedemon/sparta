extends GutTest
## A block in open order is ordered to ground beyond a friendly block that stands across its way.
## It must not press on against them for good, its men working out of their ranks: it marches round
## them and stands at rest where it was ordered to, every man behind his file-mate.

const GOAL := Vector2(600, 700)
## How long the march may take, ticks. A block that never comes to rest runs it out.
const MARCH_LIMIT := 6000
## At rest: no man moves farther than this in a tick, wu, for this many ticks running.
const STILL_STEP := 0.05
const STILL_TICKS := 60

var _battle: Node = null


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


func _start(scenario: Array) -> Array[Unit]:
	Replay.forced_seed = 2103
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.scenario = scenario
	add_child(_battle)
	for _i in range(8):
		await get_tree().physics_frame
	var out: Array[Unit] = []
	for child in _battle._units.get_children():
		if child is Unit:
			out.append(child)
	out.sort_custom(func(a: Unit, b: Unit) -> bool: return a.uid < b.uid)
	return out


## The men level with or past the man one rank ahead of them in their file, along the way the
## block faces; every man of a block whose men hold no files.
func _out_of_rank(u: Unit) -> int:
	if u._sim_soldier_rank.size() != u._sim_soldier_pos.size():
		return u._sim_soldier_pos.size()
	var at := {}
	for i in range(u._sim_soldier_pos.size()):
		at[Vector2i(u._sim_soldier_file[i], u._sim_soldier_rank[i])] = u._sim_soldier_pos[i]
	var n := 0
	for place: Vector2i in at:
		var ahead: Variant = at.get(place - Vector2i(0, 1))
		if ahead != null and ((ahead as Vector2) - (at[place] as Vector2)).dot(u.facing) <= 0.0:
			n += 1
	return n


func test_a_block_in_open_order_goes_round_friends_and_comes_to_rest_in_its_ranks() -> void:
	var units: Array[Unit] = await _start([
		{"team": 0, "type": "Spearmen", "x": 600, "y": 300, "count": 64, "frontage": 16,
			"facing": [0, 1], "formation": Unit.FORMATION_LOOSE},
		{"team": 0, "type": "Spearmen", "x": 600, "y": 480, "count": 64, "frontage": 16,
			"facing": [0, 1]}])
	var block: Unit = units[0]
	for _i in range(60):
		await get_tree().physics_frame
	_battle.enqueue_order([block.uid], GOAL, -1)
	var still := 0
	var rest_at := -1
	for t in range(MARCH_LIMIT):
		var before: PackedVector2Array = block._sim_soldier_pos.duplicate()
		await get_tree().physics_frame
		var step := 0.0
		for i in range(before.size()):
			step = maxf(step, before[i].distance_to(block._sim_soldier_pos[i]))
		still = still + 1 if step <= STILL_STEP else 0
		if still >= STILL_TICKS and t > STILL_TICKS * 2:
			rest_at = t
			break
	assert_gt(rest_at, 0, "it comes to rest")
	assert_lt(block.position.distance_to(GOAL), Unit.RADIUS, "on the ground it was ordered to")
	assert_eq(_out_of_rank(block), 0, "every man behind the man he follows")
