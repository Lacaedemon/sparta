extends GutTest
## Whole battles, their units marching on orders, go the same with the C++ library as on the scripts
## alone (native/README.md): on every tick each man stands on the same spot, and each block is held up by
## the same friend. Where the library is not built there is nothing to compare, and these are pending.

var _was_enabled: bool = NativeSim.enabled
var _battle: Node = null


func after_each() -> void:
	NativeSim.enabled = _was_enabled
	Replay.forced_seed = -1
	_end()
	await get_tree().physics_frame


func _end() -> void:
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null


func _block(type: String, at: Vector2, men: int, files: int, facing: Vector2) -> Dictionary:
	var block: Dictionary = {"team": 0, "type": type, "x": at.x, "y": at.y, "count": men,
			"frontage": files, "facing": [facing.x, facing.y]}
	if type == "Infantry":
		block.merge({"file_major_reform": true, "relational_keeping": true})
	return block


## Fight the battle of `scenario` among `rocks` for `ticks`, each block sent to its place in `goals`, and
## give each tick's men's positions, whom each block is held up by, and how many files it stands in.
func _fought(native: bool, scenario: Array, rocks: Array, goals: Array, ticks: int) -> Array:
	NativeSim.enabled = native
	Replay.forced_seed = 2330
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true
	_battle.terrain = []
	_battle.rivers.assign([])
	_battle.scenario = scenario
	add_child(_battle)
	for _i in range(8):
		await get_tree().physics_frame
	for r: Rect2 in rocks:
		PathField.active.block_rect(r)
	var units: Array = _battle._units.get_children().filter(func(c: Node) -> bool: return c is Unit)
	units.sort_custom(func(a: Unit, b: Unit) -> bool: return a.uid < b.uid)
	for k in range(units.size()):
		_battle.enqueue_order([units[k].uid], goals[k], -1)
	var out: Array = []
	for _t in range(ticks):
		await get_tree().physics_frame
		out.append(units.map(func(u: Unit) -> Array: return [u._sim_soldier_pos.to_byte_array(),
				u._held_up_by, u.formation_files(u.soldiers)]))
	_end()
	await get_tree().physics_frame
	return out


## Fight it both ways; the first tick that differs, or -1, and what the scripts' own battle came to.
func _compared(scenario: Array, rocks: Array, goals: Array, ticks: int) -> Array:
	var ours: Array = await _fought(false, scenario, rocks, goals, ticks)
	var began: int = NativeBodies.stepped
	var theirs: Array = await _fought(true, scenario, rocks, goals, ticks)
	assert_gt(NativeBodies.stepped, began, "the library stepped the men")
	for t in range(ticks):
		if ours[t] != theirs[t]:
			return [t, ours]
	return [-1, ours]


## Two bodies of horse meet at the end of a wall. Neither has a guide, so nobody may ask his pace of them:
## asking it notes, for the block, whom he is held up by.
func test_horse_that_meet_round_a_wall() -> void:
	if not NativeSim.is_built():
		pending("the C++ library is not built here")
		return
	var out: Array = await _compared([_block("Cavalry", Vector2(555, 200), 20, 5, Vector2.DOWN),
			_block("Cavalry", Vector2(645, 650), 24, 6, Vector2.UP)], [Rect2(590, 250, 20, 350)],
			[Vector2(850, 800), Vector2(350, 60)], 240)
	assert_eq(out[0], -1, "the first tick that differs")


## Foot whose men keep on each other go through a gap narrower than their front: their files fall back,
## and the guide goes at the pace the gap lets them.
func test_foot_that_fall_back_at_a_gap() -> void:
	if not NativeSim.is_built():
		pending("the C++ library is not built here")
		return
	var out: Array = await _compared([_block("Infantry", Vector2(600, 260), 60, 12, Vector2.DOWN)],
			[Rect2(250, 420, 280, 70), Rect2(670, 420, 280, 70)], [Vector2(600, 760)], 900)
	assert_eq(out[0], -1, "the first tick that differs")
	assert_true(out[1].any(func(tick: Array) -> bool: return tick[0][2] < 12), "files fell back")
