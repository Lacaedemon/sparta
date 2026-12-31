extends GutTest
## DemoDefects.stepping_up: a clip's check allows the men behind a fallen man the time to step up.


## A block whose farthest man is `far` (wu) from his place at each sample, ten ticks apart, and which loses
## one man at the second sample.
func _series(far: Array, counts: Array) -> Dictionary:
	return {"ticks": range(far.size()).map(func(i: int) -> int: return i * 10),
			"counts": counts, "follow_far": far}


func _allowed(s: Dictionary, i: int) -> bool:
	return DemoDefects.stepping_up(s, i, 120.0, 10.0, 60.0)


func test_a_man_has_the_time_to_ride_up_a_rank() -> void:
	var far: Array = []
	var counts: Array = []
	for i in 22:
		far.append(120.0)
		counts.append(36 if i == 0 else 35)
	var s: Dictionary = _series(far, counts)
	assert_false(_allowed(s, 0), "nobody has fallen")
	assert_true(_allowed(s, 1), "his front man has just fallen")
	assert_true(_allowed(s, 19), "3 s on: 2 s to ride a rank's depth, and one to set off")
	assert_false(_allowed(s, 21), "he has had the time")


func test_a_man_farther_off_than_a_rank_is_not_stepping_up() -> void:
	assert_true(_allowed(_series([0.0, 129.0], [36, 35]), 1), "a rank, give or take")
	assert_false(_allowed(_series([0.0, 131.0], [36, 35]), 1), "farther than one loss can put him")
	assert_true(_allowed(_series([0.0, 240.0], [36, 34]), 1), "two men fell before him")


func test_a_block_that_loses_nobody_is_judged() -> void:
	assert_false(_allowed(_series([50.0, 50.0], [36, 36]), 1))
	assert_false(_allowed(_series([50.0, 50.0], [36, 40]), 1), "men who join are no loss")
	assert_false(DemoDefects.stepping_up({"ticks": [1]}, 0, 120.0, 10.0, 60.0), "an older dump")
