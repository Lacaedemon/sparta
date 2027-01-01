extends GutTest
## The stage of the river tests that walk whole blocks over a ford (test_rivers.gd, test_ford_turns.gd): a river
## with fords on open ground, the blocks beside it, and the march over. Not a test script (no test_ prefix), so
## the runner never collects it.

const FAR_BANK := 500.0   # of the river the battles below are fought on
const FORD: Array = [{"from": 560, "to": 680, "depth_m": 0.7}]

var _battle: Node = null
var _fewest_files: int = 99   # that _goes_over saw


func after_each() -> void:
	Replay.forced_seed = -1
	if is_instance_valid(_battle):
		_battle.free()
		await get_tree().physics_frame
	_battle = null
	PathField.active = null
	PathField.active_mounted = null


## A river 10 m across and `depth` m deep, over the whole field from y = 300, with `fords`, its water running at
## `current_mps`, and the blocks `specs` on it. Returns the units, in order.
func _start(fords: Array, specs: Array, depth: float = 1.9, terrain: Array = [], rolls: int = 77,
		current_mps: float = 0.0) -> Array[Unit]:
	Replay.forced_seed = rolls
	_battle = load("res://scenes/Battle.tscn").instantiate()
	_battle.drill_mode = specs.all(func(s: Dictionary) -> bool: return s["team"] == 0)
	_battle.all_teams_control = true   # nobody but the test gives orders
	_battle.field = Rect2(0, 0, 1100, 900)
	_battle.terrain = terrain
	_battle.rivers.assign(RiverMap.parse([{"rect": [0, 300, 1100, 200], "flow": "x", "depth_m": depth,
			"bank_rise_m": 0.2, "bank_run_m": 0.5, "shelf_m": 4.3, "fords": fords, "current_mps": current_mps}])["rivers"])
	_battle.scenario = specs
	add_child(_battle)
	for _i in range(5):
		await get_tree().physics_frame
	var out: Array[Unit] = []
	for child in _battle._units.get_children():
		if child is Unit:
			out.append(child)
	out.sort_custom(func(a: Unit, b: Unit) -> bool: return a.uid < b.uid)
	return out


func _foot(count: int, at: Vector2, team: int = 0) -> Dictionary:
	return {"team": team, "type": "Infantry", "x": at.x, "y": at.y, "count": count, "facing": [0, 1 - 2 * team]}


## The men of `u` in water too deep for them.
func _drowning(u: Unit) -> int:
	return Array(u._sim_soldier_pos).filter(PathField.for_unit(u).is_blocked).size()


func _over(u: Unit) -> int:
	return Array(u._sim_soldier_pos).filter(func(p: Vector2) -> bool: return p.y > FAR_BANK).size()


## How far `u` stands from its `mark` once its last men, whom the water held back, have come up to those who are there.
func _off(u: Unit, mark: Vector2) -> float:
	for _t in range(1500):
		if u.position.distance_to(mark) < 10.0:
			break
		await get_tree().physics_frame
	return u.position.distance_to(mark)


## Order `u` to `mark` and wait till its march is over: whether it came there, no man of it in the deep.
func _goes_over(u: Unit, mark: Vector2) -> bool:
	_battle.enqueue_order([u.uid], mark, -1)
	var dry: bool = true
	_fewest_files = 99
	for t in range(7000):
		await get_tree().physics_frame
		_fewest_files = mini(_fewest_files, u.formation_files(u.soldiers))
		dry = dry and not PathField.for_unit(u).is_blocked(u.position) and (t % 20 > 0 or _drowning(u) == 0)
		if t > 120 and not u.has_move_target and u.current_order == null:
			break
	return dry and u.position.distance_to(mark) < 10.0
