extends GutTest
## The enemy's leader calls for the anti-cavalry square by the riders nearest his men, and in time for
## the square to stand before they are on it (SquareInTime).

## Ticks in which nine in ten of 100 spearmen stand in square (measured: SquareInTime.FORM_SECONDS).
const FORMED_TICKS: int = 162


func _block(count: int, files: int, at: Vector2, horse: bool) -> Unit:
	var u := Unit.new()
	u.max_soldiers = count
	u.soldiers = count
	add_child_autofree(u)
	u.is_cavalry = horse
	u.frontage_override = files
	u.position = at
	return u


## 24 horse on a front of `files`, riding at `pace` down on the edge of 100 foot from `gap` off.
func _riders(foot: Unit, files: int, gap: float, pace: float) -> Unit:
	var horse := _block(24, files, Vector2(0, -2000), true)
	horse.accel = 40.0
	horse.move_speed = 170.0
	horse.position.y += WordAlongLine.gap_between(foot, horse) - gap
	horse._approach_velocity = Vector2(0, pace)
	return horse


func test_wide_and_deep_horse_equally_far_off_bring_the_square_alike() -> void:
	var foot := _block(100, 10, Vector2.ZERO, false)
	for files: int in [24, 4]:
		var horse := _riders(foot, files, 250.0, 34.0)
		assert_almost_eq(WordAlongLine.gap_between(foot, horse), 250.0, 0.5, "staged %d wide" % files)
		assert_true(SquareInTime.calls_for_it(foot, horse), "%d wide, near enough" % files)
		horse.position.y -= 100.0
		assert_false(SquareInTime.calls_for_it(foot, horse), "%d wide, too far yet" % files)


func test_faster_horse_bring_the_square_from_further_off() -> void:
	var foot := _block(100, 10, Vector2.ZERO, false)
	assert_false(SquareInTime.calls_for_it(foot, _riders(foot, 12, 450.0, 34.0)), "at a walk")
	assert_true(SquareInTime.calls_for_it(foot, _riders(foot, 12, 450.0, 170.0)), "at a gallop")


func test_horse_bound_elsewhere_do_not_bring_the_square() -> void:
	var foot := _block(100, 10, Vector2.ZERO, false)
	var horse := _riders(foot, 12, 250.0, 34.0)
	for course: Vector2 in [Vector2(0, -34), Vector2(34, 0), Vector2.ZERO]:
		horse._approach_velocity = course
		assert_false(SquareInTime.calls_for_it(foot, horse), "on course %s" % course)
	horse._approach_velocity = Vector2(0, 34)
	horse.position.x += 1500.0
	assert_false(SquareInTime.calls_for_it(foot, horse), "riding past, well to one side")


func test_horse_standing_close_by_do_not_stop_the_foot_marching_at_them() -> void:
	var foot := _block(100, 10, Vector2.ZERO, false)
	assert_false(SquareInTime.calls_for_it(foot, _riders(foot, 24, 60.0, 0.0)), "standing")
	assert_true(SquareInTime.calls_for_it(foot, _riders(foot, 24, 60.0, 20.0)), "once they set off")


func test_ground_covered_gathers_pace_and_then_holds_it() -> void:
	assert_almost_eq(SquareInTime.ground_covered(0.0, 40.0, 160.0, 2.0), 80.0, 0.01, "still gathering")
	assert_almost_eq(SquareInTime.ground_covered(0.0, 40.0, 160.0, 5.0), 480.0, 0.01, "4 s, then 1 at 160")
	assert_almost_eq(SquareInTime.ground_covered(160.0, 40.0, 160.0, 3.0), 480.0, 0.01, "flat out")
	assert_almost_eq(SquareInTime.ground_covered(50.0, 0.0, 160.0, 2.0), 100.0, 0.01, "no more to give")


## In a battle the square stands before the first rider is among the men, whichever way the horse are
## drawn up. By the middle of the squadron, the word to receive a deep column comes after contact.
func test_the_square_stands_before_the_horse_arrive() -> void:
	for files: int in [20, 5]:
		for at_seed: int in [23151, 23152]:
			await _ride_down(files, at_seed)


func _ride_down(files: int, at_seed: int) -> void:
	Replay.forced_seed = at_seed
	var battle: Node = load("res://scenes/Battle.tscn").instantiate()
	battle.terrain = []
	battle.scenario = [
		{"team": 0, "type": "Cavalry", "x": 800, "y": 940, "count": 20, "frontage": files,
				"facing": [0, -1]},
		{"team": 1, "type": "Spearmen", "x": 800, "y": 300, "count": 100, "facing": [0, 1]},
	]
	add_child(battle)
	await get_tree().physics_frame
	var by_team: Array[Unit] = [null, null]
	for u: Unit in get_tree().get_nodes_in_group("units"):
		if battle.is_ancestor_of(u):
			by_team[u.team] = u
	battle.enqueue_order([by_team[0].uid], by_team[1].position, by_team[1].uid)
	var called: int = -1
	var met: int = -1
	while battle.current_tick() < 1100 and met < 0:
		await get_tree().physics_frame
		if called < 0 and by_team[1].in_square():
			called = battle.current_tick()
		if by_team[1]._in_enemy_contact:
			met = battle.current_tick()
	var told := "%d wide, seed %d: called at %d, met at %d" % [files, at_seed, called, met]
	assert_gt(met, 0, "the horse arrive; " + told)
	assert_between(called, 1, met - FORMED_TICKS, told)
	battle.free()
