extends GutTest
## A lone block halving its front (N) with nothing dealt to undo: every man walks to a new place,
## and the men held up by comrades on the way must not draw the block's ground after them. A block
## whose men keep on each other draws in on its guide, the leader of the right-hand file, who stands.

const SPAWN := Vector2(760, 300)
## Every man who comes to his place is on it by tick 1000; the watch runs on past it.
const TICKS := 1400

var _battle: Node = null


func after_each() -> void:
	get_tree().paused = false
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
	_battle = null
	await get_tree().physics_frame


func _stage(count: int, files: int, keeps: bool) -> Unit:
	Replay.forced_seed = 1
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = true   # set before add_child so Battle._ready reads it
	_battle.scenario = [
		{"team": 0, "type": "Spearmen", "formation": Unit.FORMATION_LOOSE, "x": SPAWN.x,
			"y": SPAWN.y, "count": count, "frontage_override": files, "facing": [0, 1],
			"relational_keeping": keeps},
	]
	add_child(_battle)
	for u in get_tree().get_nodes_in_group("units"):
		if u is Unit and u.team == 0:
			return u
	return null


## Narrow to half the files and watch `position` every tick: the farthest it ever gets from where
## the block stood, or if it `keeps` on its men how far its guide gets from where he stood.
func _narrow(count: int, files: int, keeps: bool = false) -> Dictionary:
	var u: Unit = _stage(count, files, keeps)
	for _t in range(10):
		await get_tree().physics_frame
	var guide: int = SoldierKeepingGuide.guide_of(u)
	var from: Vector2 = u._sim_soldier_pos[guide] if keeps else u.position
	u.set_frontage(files / 2)
	var farthest: float = 0.0
	for _t in range(TICKS):
		await get_tree().physics_frame
		farthest = maxf(farthest, (u._sim_soldier_pos[guide] if keeps else u.position).distance_to(from))
	return {"files": UnitFormation.frontage(u), "farthest": farthest}


func test_a_narrowing_block_keeps_its_ground() -> void:
	for shape in [[48, 12], [64, 16]]:
		var got: Dictionary = await _narrow(shape[0], shape[1])
		assert_eq(got["files"], shape[1] / 2, "the block narrowed")
		assert_lt(got["farthest"], Unit.REFORM_SETTLE_EPS,
				"%d men: the ground stays where the men who stand keep it" % shape[0])
		await after_each()


func test_a_narrowing_block_draws_in_on_its_guide_who_stands() -> void:
	var got: Dictionary = await _narrow(48, 12, true)
	assert_eq(got["files"], 6, "the block narrowed")
	assert_lt(got["farthest"], Unit.REFORM_SETTLE_EPS, "and its guide stood")
