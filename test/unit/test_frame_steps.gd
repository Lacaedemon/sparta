extends GutTest
## How many ticks a frame may run when a battle is too large to keep up (FrameSteps).

const TICK := 1.0 / 60.0

var _steps: int


func before_each() -> void:
	_steps = Engine.max_physics_steps_per_frame


func after_each() -> void:
	Engine.max_physics_steps_per_frame = _steps


func test_a_battle_that_keeps_up_may_run_as_many_as_ever() -> void:
	assert_eq(FrameSteps.allowed(0.0, TICK, 8), 8)
	assert_eq(FrameSteps.allowed(TICK, TICK, 8), 8)


func test_a_battle_that_cannot_keep_up_runs_as_many_as_fit_in_a_frame() -> void:
	assert_eq(FrameSteps.allowed(0.02, TICK, 8), 3, "three of 20 ms fit in a fifteenth of a second")
	assert_eq(FrameSteps.allowed(0.02, TICK, 2), 2, "but never more than the engine allows")
	assert_eq(FrameSteps.allowed(0.5, TICK, 8), 1, "one tick runs however long it takes")
	assert_eq(FrameSteps.allowed(0.02, TICK, 8, 0.1), 5)


func test_a_battle_cuts_its_ticks_while_it_is_slow_and_gives_them_back() -> void:
	Engine.max_physics_steps_per_frame = 8
	var battle: Node = load("res://scripts/Battle.gd").new()
	autofree(battle)
	assert_false(battle.keep_picture_moving, "there is no picture without a screen")
	var cost: Array = [0.03]
	battle.tick_cost = func() -> float: return cost[0]
	battle._keep_recorded_pace()
	assert_eq(Engine.max_physics_steps_per_frame, 8)
	battle.keep_picture_moving = true
	battle._keep_recorded_pace()
	assert_eq(Engine.max_physics_steps_per_frame, 2)
	cost[0] = 0.1
	battle._keep_recorded_pace()
	assert_eq(Engine.max_physics_steps_per_frame, 1, "it cuts from what the engine had, not from its own cut")
	cost[0] = 0.022
	battle._keep_recorded_pace()
	assert_eq(Engine.max_physics_steps_per_frame, 3)
	cost[0] = 0.01
	battle._keep_recorded_pace()
	assert_eq(Engine.max_physics_steps_per_frame, 8)
