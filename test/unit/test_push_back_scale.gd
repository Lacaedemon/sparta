extends GutTest
## What the push-back pass costs on a big field: the men of a corps far from any enemy never enter
## it, the battle's first step included, and one man shoved a long way makes nobody else look further.
## Both read who is looked at, never the clock.

const R := 4.5            # a foot soldier's body radius, wu
const TOUCH := 2.0 * R
const CORPS := 600        # over FormationTier.EDGE_GAP_MAX_SOLDIERS: judged by its centre


func after_each() -> void:
	Replay.forced_seed = -1
	SimOps.enabled = false
	SimOps.reset()


## Two lines in contact, with a corps of team 0 standing `back` wu behind its own.
func _stage(back: float) -> Node2D:
	Replay.forced_seed = 12345
	var battle: Node2D = load("res://scenes/Battle.tscn").instantiate()
	battle.drill_mode = true
	battle.terrain = []
	battle.scenario = [
		{"team": 0, "type": "Infantry", "x": 800.0, "y": 490.0, "count": 60},
		{"team": 1, "type": "Infantry", "x": 800.0, "y": 600.0, "count": 60},
		{"team": 0, "type": "Infantry", "x": 800.0, "y": 490.0 - back, "count": CORPS},
	]
	add_child_autofree(battle)
	return battle


func _units(battle: Node2D) -> Array:
	return get_tree().get_nodes_in_group("units").filter(battle.is_ancestor_of)


func _corps(battle: Node2D) -> Unit:
	return _units(battle).filter(func(u: Unit) -> bool: return u.max_soldiers == CORPS)[0]


## The soldier step runs ahead of the tick's tier pass, so a battle's first one comes before any unit
## has been sent to the far tier. The men of the corps the pass is about to send there are not put on
## the field for it, so none of them is in the push-back crowd (PushBackUnits.resolve takes the units
## with men on the field); the men of the two lines are.
func test_no_man_bound_for_the_far_tier_is_in_the_first_pass() -> void:
	var battle: Node2D = _stage(800.0)
	assert_eq(battle.current_tick(), 0, "setup: no tier pass has run")
	battle._on_soldier_tick()
	for u: Unit in _units(battle):
		assert_eq(u._sim_soldier_pos.size(), 0 if u == _corps(battle) else 60,
				"uid %d, %d men" % [u.uid, u.max_soldiers])
	battle._tick_tier_transitions()
	assert_eq(_corps(battle).tier, FormationTier.FAR, "setup: the pass sends the corps far")


## A corps near enough to stay close steps on the first tick like everyone else.
func test_a_corps_that_stays_close_is_in_the_first_pass() -> void:
	var battle: Node2D = _stage(300.0)
	battle._on_soldier_tick()
	assert_eq(_corps(battle)._sim_soldier_pos.size(), CORPS, "every man of it steps")
	battle._tick_tier_transitions()
	assert_eq(_corps(battle).tier, FormationTier.CLOSE, "setup: the pass leaves it close")


## An order given on the first tick, after that first step, still keeps its unit close (a
## reinforcement files in man by man, TierTransition.can_demote): sitting the step out sends nobody
## far, and the corps has its men on the field from its next step.
func test_an_order_on_the_first_tick_still_keeps_the_corps_close() -> void:
	var battle: Node2D = _stage(800.0)
	battle._on_soldier_tick()
	var corps: Unit = _corps(battle)
	corps.current_order = Order.new()
	corps.current_order.type = Order.Type.REINFORCE
	battle._tick_tier_transitions()
	assert_eq(corps.tier, FormationTier.CLOSE, "the order keeps it close")
	battle._on_soldier_tick()
	assert_eq(corps._sim_soldier_pos.size(), CORPS, "and its men step")


## A field of `side` by `side` men a little over touching apart, each moved a hair from where the
## grid stood him, the first of them by `shove` besides; returns how many men the look-up for new
## pairs reads (SimOps.GRID_CANDIDATE).
func _men_read(side: int, shove: float) -> int:
	var c := SoldierPushBack.Crowd.new()
	c.add_group(TOUCH, [] as Array[Rect2])
	for k in range(side * side):
		var p := Vector2(k % side, k / side) * TOUCH * 1.1
		c.add(p, p, Vector2.ZERO, 1.0, R, 30.0, 0, 0, true, false)
	var n: int = c.pos.size()
	var grid := PushBackGrid.new(c.pos, TOUCH)
	for k in range(n):
		c.pos[k] += Vector2(0.1, 0.0)
	c.pos[0] -= Vector2(shove, 0.0)   # off the field, away from everyone
	var heat := PackedByteArray()
	heat.resize(n)
	heat.fill(1)
	var reach := PackedFloat32Array()   # nobody was expected to move at all
	reach.resize(n)
	var moved := PackedFloat32Array()
	moved.resize(n)
	SimOps.enabled = true
	SimOps.reset()
	PushBackShoved._meet_shoved(c, grid, PackedInt32Array(), {}, heat, reach, moved)
	var read: int = SimOps.peek(SimOps.GRID_CANDIDATE)
	SimOps.enabled = false
	return read


## One man shoved right across the field makes no other man look further for the bodies he meets:
## the men read are no more than with nobody shoved far. Looking out as far as anyone was shoved, all
## 400 men would each read the whole field.
func test_one_man_shoved_far_makes_nobody_else_look_further() -> void:
	var near: int = _men_read(20, 0.0)
	assert_gt(near, 400, "setup: every man looks round himself")
	assert_lte(_men_read(20, 20.0 * TOUCH), near, "no more men read")


## The bodies a shoved man meets are taken in the order the tick's grid holds them (by column, by row,
## by index), whatever way he was shoved, so the pairs settle in one order run after run.
func test_a_shoved_man_meets_the_others_in_the_grids_order() -> void:
	var grid := PushBackGrid.new(PackedVector2Array([Vector2(25, 5), Vector2(5, 25), Vector2(5, 5),
			Vector2(15, 5), Vector2(6, 6)]), 10.0)
	assert_eq(PushBackShoved._in_grid_order(PackedInt32Array([0, 1, 2, 3, 4]), grid),
			PackedInt32Array([2, 4, 1, 3, 0]))
