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
