extends GutTest
## The press on each man (SoldierSqueeze): a file driven into a man against rock or a trunk
## presses him with its legs' push, the edge of his ground bears nothing, and the rock bears a
## step on the faces of its union.

const PressCrowd = preload("res://test/helpers/press_crowd.gd")
const DELTA := PressCrowd.DELTA
const R := PressCrowd.R
const TOUCH := PressCrowd.TOUCH
const ACCEL := PressCrowd.ACCEL
const PACE := PressCrowd.PACE


func after_each() -> void:
	GroundField.active = null


func test_the_press_on_a_man_pinned_against_rock_is_what_the_file_pushes() -> void:
	var rock: Array[Rect2] = [Rect2(R, -50, 40, 100)]   # he stands at its margin from the start
	for k in [1, 3, 6, 10, 15]:
		var men := PressCrowd.file(k, Vector2(0, 0), Vector2(30, 0))
		men.append(PressCrowd.Man.new(Vector2(0, 0)))
		var press: float = 0.0   # over the last second: float32 roundoff wobbles it tick to tick
		for t in range(900):
			var f: float = PressCrowd.tick(men, rock).compression[k]
			press += f / 60.0 if t >= 840 else 0.0
		assert_almost_eq(press, PressCrowd.pinned_compression(k), 0.01 * PressCrowd.pinned_compression(k),
				"%d men pinning him press him with their push, not more" % k)


## A file of `k` men of one file (Crowd.file), who stop short if `stops`, each making for a place a
## body ahead of where he stands, behind a front man at the origin driving at `drive` to a place a
## body ahead of him: a file walking up into its front man.
func _walking_file(k: int, stops: bool, drive: Vector2) -> Array:
	var men := PressCrowd.file(k, Vector2(0, 0), Vector2(30, 0))
	men.append(PressCrowd.Man.new(Vector2(0, 0), drive))
	for m in men:
		m.stops = stops or m == men[k]
		m.file = 0
		m.place = m.pos + Vector2(TOUCH, 0)
	return men


## A man walking into a comrade who did not give way to his touch last tick leans on him
## (PushBackLean): a file of three men who stop short, walking into their front man where the rock
## holds him (he steps into it, and stands), press him with their push in every tick, as a file of
## runners does, and no body goes into another. A file walking into a front man nothing holds does
## not lean on him, as before men leaned: behind one who stands it never feels him held, and behind
## one who walks on, slower, it keeps its interval, every man touching the next.
func test_a_file_walking_into_a_man_held_in_front_presses_him_and_one_who_is_free_it_does_not() -> void:
	var k := 3
	var rock: Array[Rect2] = [Rect2(R, -50, 40, 100)]   # he stands at its margin from the start
	var press: Array[float] = []   # on him over the last second, from runners and from walkers
	var least: float = INF   # the least press the walkers put on him in any tick of it
	var nearest: float = INF   # the nearest two walkers came, over it
	for stops: bool in [false, true]:
		var men := _walking_file(k, stops, Vector2(30, 0))
		var sum: float = 0.0
		for t in range(900):
			var f: float = PressCrowd.tick(men, rock).compression[k]
			if t >= 840:
				sum += f / 60.0
				if stops:
					least = minf(least, f)
					for m in range(k):
						nearest = minf(nearest, men[m].pos.distance_to(men[m + 1].pos))
		press.append(sum)
	assert_gt(press[0], PressCrowd.pinned_compression(k), "setup: the runners press him")
	assert_almost_eq(press[1], press[0], 0.01 * press[0], "three men walking into him press him as runners do")
	assert_gt(least, 0.0, "in every tick")
	assert_gt(nearest, TOUCH - 0.01, "no body goes into another")
	var standing := _walking_file(k, true, Vector2.ZERO)
	var leaned: bool = false   # whether any man of the file ever felt him held fast
	for _t in range(900):
		PressCrowd.tick(standing)
		for m in range(k):
			leaned = leaned or not standing[m].held.is_empty()
	assert_false(leaned, "a file walking into a man standing free does not lean on him")
	var free := _walking_file(k, true, Vector2(10, 0))
	free[k].vel = Vector2(10, 0)
	for m in free:
		m.place = m.pos + Vector2(1000, 0)   # far ahead: the leader walks on, and his file after him
	var gaps: Array[float] = [INF, 0.0]   # the nearest and farthest two men came, over the last second
	for t in range(900):
		PressCrowd.tick(free)
		if t >= 840:
			for m in range(k):
				var d: float = free[m].pos.distance_to(free[m + 1].pos)
				gaps = [minf(gaps[0], d), maxf(gaps[1], d)]
	assert_gt(gaps[0], TOUCH - 0.01, "behind a man who walks on, no body goes into another")
	assert_lt(gaps[1], TOUCH + 0.01, "and every man keeps touching the next")


## Only the part of a man's step into the way a comrade is held leans on him (PushBackLean): a man
## walking along a rock face into the comrade ahead of him in his file, who steps into the rock
## and stands there held, half a wu further off the face than him, stops short of him and does not
## shove him along the face, though the line between them leans a little into the rock.
func test_a_man_walking_along_the_face_into_a_comrade_held_by_the_rock_stops_short_of_him() -> void:
	var rock: Array[Rect2] = [Rect2(-50, -40, 100, 40)]   # its face along y = 0, the men below it
	var held := PressCrowd.Man.new(Vector2(0, R), Vector2(0, -30))
	var walker := PressCrowd.Man.new(Vector2(-sqrt(TOUCH * TOUCH - 0.25), R + 0.5), Vector2(30, 0))
	var men := [walker, held]
	for m in men:
		m.file = 0
		m.place = m.pos + Vector2(TOUCH, 0)
	held.place = held.pos
	var nearest: float = INF   # the nearest the two came
	var leaned: bool = false   # whether the walker ever felt him held fast against him
	for _t in range(120):
		PressCrowd.tick(men, rock)
		nearest = minf(nearest, walker.pos.distance_to(held.pos))
		leaned = leaned or not walker.held.is_empty()
	assert_true(leaned, "setup: the walker feels him held fast against him")
	assert_almost_eq(held.pos.x, 0.0, 0.01, "he is not shoved along the face")
	assert_gt(nearest, TOUCH - 0.01, "the walker stops short of him")


## A man's legs hold what presses him with the strength he does not spend driving
## (SoldierSqueeze.solve): an enemy pinned against rock by a file loads it about as much stepping a
## little toward the file, his step stopped there, as standing still, with no jump as his drive
## comes up from nothing.
func test_a_pinned_man_stepping_a_little_toward_the_file_loads_the_rock_as_one_standing() -> void:
	var rock: Array[Rect2] = [Rect2(R, -50, 40, 100)]
	var k := 6
	var press: Array[float] = []
	for back: Vector2 in [Vector2.ZERO, Vector2(-0.05, 0)]:   # wu/s: a step far under his strength
		var men := PressCrowd.file(k, Vector2(0, 0), Vector2(30, 0))
		var foe := PressCrowd.Man.new(Vector2(0, 0), back, false)   # an enemy: he stops short of nobody
		foe.team = 1
		men.append(foe)
		var sum: float = 0.0   # over the last second, as for the file above
		for t in range(900):
			var c: SoldierPushBack.Crowd = PressCrowd.tick(men, rock)
			sum += c.compression[k] / 60.0 if t >= 840 else 0.0
		press.append(sum)
	assert_almost_eq(press[0], PressCrowd.pinned_compression(k), 0.01 * press[0], "setup: standing")
	assert_almost_eq(press[1], press[0], 0.01 * press[0], "stepping a little toward the file")


## Two men driving into each other pass only to each other, a ring (SoldierSqueeze.solve): an
## enemy pinned against rock steps into the front man of a file driving him there. The press on
## each man, the rock's load on the enemy among it, is the same whichever of the two comes first
## in the crowd.
func test_a_head_on_clash_presses_each_man_the_same_whatever_the_crowd_order() -> void:
	var rock: Array[Rect2] = [Rect2(R, -50, 40, 100)]
	var k := 6
	var loads: Array[PackedFloat32Array] = []
	for foe_first: bool in [false, true]:
		var men := PressCrowd.file(k, Vector2(0, 0), Vector2(30, 0))
		var foe := PressCrowd.Man.new(Vector2(0, 0), Vector2(-0.05, 0), false)
		foe.team = 1
		men.insert(0 if foe_first else k, foe)
		var c: SoldierPushBack.Crowd
		for _t in range(600):
			c = PressCrowd.tick(men, rock)
		var press := PackedFloat32Array()   # the file from its back, then the enemy
		for m in range(k + 1):
			press.append(c.compression[m + 1 if foe_first else m] if m < k else c.compression[0 if foe_first else k])
		loads.append(press)
	for m in range(k + 1):
		assert_almost_eq(loads[1][m], loads[0][m], 1e-3 * loads[0][m] + 1e-3, "man %d of the file, %d the enemy" % [m, k])


## A trunk at `at` as broad as an old beech, and a broad boulder far off.
func _stand(at: Vector2) -> void:
	GroundField.active = GroundField.from_terrain([])
	GroundField.active.standing = StandingBodies.new()
	for b: Vector3 in [Vector3(at.x, at.y, 3.3), Vector3(0, 300, 20)]:
		GroundField.active.standing._patches.append({"rect": Rect2(b.x - 50, b.y - 50, 100, 100),
				"spacing": 100.0, "radius": b.z, "columns": 1, "rows": 1, "spots": PackedVector2Array([Vector2(b.x, b.y)])})


## A trunk bears a press as the rock does (PushBackHold.trunk_into): a file of k men driven into a
## man against it presses him with 2 k - 1 men's push, and a man stepping into it loads it with his
## legs' push. A step too short for his strength to cap, slanting 60 degrees off the line to its
## centre, drives with half of it and the trunk bears that half back; one along it, away from it or
## toward it a step short of touching (though within the broad boulder's reach) bears none.
func test_a_trunk_bears_a_press_as_the_rock_does() -> void:
	var ahead := Vector2(R + 3.3, 0)
	for k in [1, 3, 6]:
		_stand(ahead)
		var men := PressCrowd.file(k, Vector2(0, 0), Vector2(30, 0))
		men.append(PressCrowd.Man.new(Vector2(0, 0)))
		var press: float = 0.0   # over the last second, as for the rock
		for t in range(900):
			var f: float = PressCrowd.tick(men).compression[k]
			press += f / 60.0 if t >= 840 else 0.0
		assert_almost_eq(press, PressCrowd.pinned_compression(k), 0.01 * PressCrowd.pinned_compression(k), "%d men pin him" % k)
	var s := 0.006   # wu: a step under ACCEL * DELTA^2
	for case: Array in [[ahead, Vector2(PACE, 0), ACCEL], [ahead, Vector2.from_angle(PI / 3.0) * s / DELTA,
			0.5 * s / (DELTA * DELTA)], [Vector2(0, R + 3.3), Vector2(PACE, 0), 0.0], [-ahead, Vector2(PACE, 0), 0.0],
			[ahead + Vector2(2.0 * PACE * DELTA, 0), Vector2(PACE, 0), 0.0]]:
		_stand(case[0])
		var man := PressCrowd.Man.new(Vector2.ZERO, case[1], false)
		man.vel = case[1]
		assert_almost_eq(PressCrowd.tick([man]).compression[0], case[2], 0.01 * case[2] + 1e-3, "a step %s, a trunk at %s" % [case[1], case[0]])


## The edge of a man's ground holds him as rock does, but it is not a body: a file driving him
## against it presses him with its own push only, and the edge adds nothing.
func test_the_edge_of_his_ground_does_not_press_him() -> void:
	var men := PressCrowd.file(10, Vector2(0, 0), Vector2(30, 0))
	men.append(PressCrowd.Man.new(Vector2(0, 0)))
	var c: SoldierPushBack.Crowd
	for _t in range(900):
		c = PressCrowd.tick(men, [], Rect2(-500, -50, 500, 100))   # he starts at the edge, as for the rock
	assert_lte(men[10].pos.x, 1e-3, "setup: the edge holds him")
	assert_almost_eq(c.compression[10], 10.0 * ACCEL, 0.01 * 10.0 * ACCEL,
			"he is pressed by the file alone")


## A man running at the back of a man fleeing as fast as he follows is not stopped by him, and
## presses him with nothing: a pursuit is no blow.
func test_a_man_fleeing_as_fast_as_he_is_followed_is_not_pressed() -> void:
	var men := [PressCrowd.Man.new(Vector2(-TOUCH, 0), Vector2(PACE, 0), false),
			PressCrowd.Man.new(Vector2.ZERO, Vector2(PACE, 0), false)]
	for m in men:
		m.vel = Vector2(PACE, 0)
	var most: float = 0.0
	for _t in range(30):
		most = maxf(most, PressCrowd.tick(men).compression[1])
	assert_eq(most, 0.0, "the man fled from is not pressed")


## Rock is real, but a felled man carried into it this tick is stopped by it, not pressed: he has
## no legs in the push, and stopping his fall is a jolt, not a load on his chest. A man standing
## stepping into it presses on it with his legs' push.
func test_rock_stops_a_felled_man_carried_into_it_and_is_pressed_by_a_standing_one() -> void:
	for down in [true, false]:
		var c := SoldierPushBack.Crowd.new()
		var rocks: Array[Rect2] = [Rect2(R, -50, 40, 100).grow(R)]
		c.add_group(TOUCH, rocks)
		var v := Vector2(60.0, 0)
		c.add(Vector2.ZERO, v * DELTA, v, 1.0, R, ACCEL, 0, 0, false, true, down, PACE, Vector2.ZERO, ACCEL)
		PushBackSettle.settle(c, DELTA)
		assert_almost_eq(c.compression[0], 0.0 if down else ACCEL, 1e-3,
				"down %s: the rock is pressed with what his legs push into it" % down)


## A man's step into the rock is read on every face he stands against, each axis alone
## (SoldierSqueezeLinks.rock_into), whatever way the rock held him off this tick: in the corner
## where two rects of the rock meet, the two faces bear the whole of his step into it, whether it
## goes straight at one face or into the corner, held off both faces, off one alone or, his own step
## stopped there, off neither; against one face, that face bears what of his step goes into it;
## where the two rects meet is a seam, no face, so stepping out of the corner along a face, or
## slanting along it, bears only what goes into that face; carried off the face it held him off,
## the rock bears none of it. His drive and the load the rock bears back on him
## (SoldierSqueeze.solve) follow, a step short enough that his legs' strength does not cap it.
func test_the_rock_bears_a_step_into_a_corner_on_both_faces_and_into_one_face_on_that_face() -> void:
	var s := 0.006   # wu: his step's length, under ACCEL * DELTA^2
	var full: float = s / (DELTA * DELTA)
	var slant := Vector2(s, -s) / sqrt(2.0)   # into the corner
	var cases: Array = [   # where he stands, the way the rock held him off, his step, drive, load
		[Vector2(0, 0), Vector2(-1, 1), Vector2(s, 0), full, full, "in the corner, straight at a face"],
		[Vector2(0, 0), Vector2(-1, 1), slant, full, full, "in the corner, into it"],
		[Vector2(0, 0), Vector2.ZERO, slant, full, full, "in the corner, his own step stopped there"],
		[Vector2(0, 0), Vector2(-1, 0), slant, full, full, "in the corner, held off one face alone"],
		[Vector2(0, 0), Vector2(0, 1), slant, full, full, "in the corner, held off the other face alone"],
		[Vector2(0, 0), Vector2.ZERO, Vector2(0, s), 0.0, 0.0, "in the corner, stepping out along a face"],
		[Vector2(0, 0), Vector2.ZERO, Vector2(s, s) / sqrt(2.0), full / sqrt(2.0), full / sqrt(2.0),
				"in the corner, slanting along a face"],
		[Vector2(0, 20), Vector2(-1, 0), slant, full / sqrt(2.0), full / sqrt(2.0), "on one face, slanting"],
		[Vector2(0, 20), Vector2.ZERO, slant, full / sqrt(2.0), full / sqrt(2.0), "on one face, not held"],
		[Vector2(-5, 20), Vector2(-1, 0), Vector2(s, 0), 0.0, 0.0, "carried off the face it held him off"],
	]
	for case: Array in cases:
		var c := SoldierPushBack.Crowd.new()
		var rocks: Array[Rect2] = [Rect2(0, 0, 40, 40), Rect2(-40, -40, 80, 40)]
		c.add_group(TOUCH, rocks)   # the first rect's west face on x = 0, the second's south on y = 0
		c.add(case[0] - case[2], case[0], Vector2.ZERO, 1.0, R, ACCEL, 0, 0, false, true)
		c.rock_n[0] = case[1]
		var none := PackedInt32Array()
		var drive: float = SoldierSqueezeLinks.build(c, none, none, DELTA)[0][0]
		assert_almost_eq(drive, case[3], 1e-3, "%s: his drive into the rock" % case[5])
		SoldierSqueeze.solve(c, none, none, DELTA)
		assert_almost_eq(c.compression[0], case[4], 1e-3, "%s: the load the rock bears back" % case[5])


## The rock's faces are the outer boundary of the union of its rects (RockFaces.of), so a step is
## read the same whatever rects make up the rock: where rects meet exactly, overlap, stack in a
## column or butt against a straight face (a T), the edge of one lying against another is a seam
## and bears nothing. A man inside the rock off every face, or on a seam inside it, has his step
## read on the face of the rock nearest him; a man just off a corner, outside the rock, is off
## the corner by more than his roundoff and bears nothing. Each step goes into a face, out of it,
## along it, or slants; his drive is full for the whole step into a face, and the rock bears back
## on him his drive into it.
func test_the_rock_bears_a_step_on_the_faces_of_its_union_whatever_rects_make_it() -> void:
	var s := 0.006   # wu: his step's length, under ACCEL * DELTA^2
	var full: float = s / (DELTA * DELTA)
	var slant: float = full / sqrt(2.0)   # a slant puts 1/sqrt(2) of its step into one face
	var rot := sqrt(2.0)
	var l_meet: Array[Rect2] = [Rect2(0, 0, 40, 40), Rect2(-40, -40, 80, 40)]
	var l_over: Array[Rect2] = [Rect2(0, 0, 40, 40), Rect2(-40, -40, 80, 45)]
	var stack: Array[Rect2] = [Rect2(0, 0, 40, 40), Rect2(0, -40, 40, 40)]
	var tiles: Array[Rect2] = [Rect2(0, -10, 40, 50), Rect2(0, -40, 40, 40)]
	var block: Array[Rect2] = [Rect2(0, 0, 40, 40)]
	# Off both faces by less than his roundoff (1e-6 of 56.6 wu), but off the corner by more.
	var off_corner := Vector2(40.00005, 40.00005)
	var cases: Array = [   # the rock, where he stands, his step, his drive, what the case is
		[l_meet, Vector2(40, 0), Vector2(0, s), 0.0, "a T: along the east face, south"],
		[l_meet, Vector2(40, 0), Vector2(0, -s), 0.0, "a T: along the east face, north"],
		[l_meet, Vector2(40, 0), Vector2(-s, 0), full, "a T: into the east face"],
		[l_meet, Vector2(40, 0), Vector2(s, 0), 0.0, "a T: out of the east face"],
		[l_meet, Vector2(40, 0), Vector2(-s, s) / rot, slant, "a T: slanting into the east face"],
		[l_over, Vector2(0, 5), Vector2(s, 0), full, "an overlapping L: into one face"],
		[l_over, Vector2(0, 5), Vector2(0, -s), full, "an overlapping L: into the other face"],
		[l_over, Vector2(0, 5), Vector2(0, s), 0.0, "an overlapping L: out along a face"],
		[l_over, Vector2(0, 5), Vector2(s, -s) / rot, full, "an overlapping L: into the corner"],
		[l_over, Vector2(0, 5), Vector2(s, s) / rot, slant, "an overlapping L: slanting along a face"],
		[stack, Vector2(0, 0), Vector2(0, s), 0.0, "stacked: along the face, south"],
		[stack, Vector2(0, 0), Vector2(0, -s), 0.0, "stacked: along the face, north"],
		[stack, Vector2(0, 0), Vector2(s, 0), full, "stacked: into the face"],
		[stack, Vector2(0, 0), Vector2(s, s) / rot, slant, "stacked: slanting into the face"],
		[tiles, Vector2(0, 0), Vector2(0, -s), 0.0, "overlapping tiles: along the face, north"],
		[tiles, Vector2(0, 0), Vector2(0, s), 0.0, "overlapping tiles: along the face, south"],
		[tiles, Vector2(0, -5), Vector2(0, -s), 0.0, "overlapping tiles, in both: along the face"],
		[tiles, Vector2(0, -5), Vector2(s, 0), full, "overlapping tiles, in both: into the face"],
		[tiles, Vector2(0, 0), Vector2(s, -s) / rot, slant, "overlapping tiles: slanting into the face"],
		[l_meet, Vector2(10, 5), Vector2(s, 0), full, "inside, the seam nearer than a face: deeper"],
		[l_meet, Vector2(10, 5), Vector2(-s, 0), 0.0, "inside, the seam nearer than a face: out"],
		[l_meet, Vector2(10, 5), Vector2(0, s), 0.0, "inside, the seam nearer than a face: along"],
		[l_meet, Vector2(10, 5), Vector2(0, -s), 0.0, "inside, the seam nearer than a face: at it"],
		[l_meet, Vector2(10, 5), Vector2(s, s) / rot, slant, "inside, the seam nearer: slanting"],
		[l_meet, Vector2(30, 0), Vector2(-s, 0), full, "on the seam: deeper from the nearest face"],
		[l_meet, Vector2(30, 0), Vector2(s, 0), 0.0, "on the seam: toward the nearest face"],
		[l_meet, Vector2(30, 0), Vector2(0, s), 0.0, "on the seam: along it, south"],
		[l_meet, Vector2(30, 0), Vector2(0, -s), 0.0, "on the seam: along it, north"],
		[block, Vector2(0, 0), Vector2(s, 0), 0.0, "on a corner of the rock: along one face past the other"],
		[block, Vector2(0, 0), Vector2(0, s), 0.0, "on a corner of the rock: along the other face"],
		[block, Vector2(0, 0), Vector2(-s, s) / rot, 0.0, "on a corner of the rock: off it past one face"],
		[block, Vector2(0, 0), Vector2(s, s) / rot, full, "on a corner of the rock: into it"],
		[block, Vector2(0, s / 4.0), Vector2(s, 0), full / 4.0,
				"by a corner of the rock: into one face as deep as the other lies"],
		[block, off_corner, Vector2(-s, -s) / rot, 0.0, "just off a corner: into it"],
		[block, off_corner + Vector2(-1e-4, 0), Vector2(-s, -s) / rot, slant,
				"just off the south face by a corner: into the corner"],
	]
	for case: Array in cases:
		var c := SoldierPushBack.Crowd.new()
		c.add_group(TOUCH, case[0])
		c.add(case[1] - case[2], case[1], Vector2.ZERO, 1.0, R, ACCEL, 0, 0, false, true)
		var none := PackedInt32Array()
		var drive: float = SoldierSqueezeLinks.build(c, none, none, DELTA)[0][0]
		# A float32 position tens of wu out rounds his step by about 1e-4 of itself.
		assert_almost_eq(drive, case[3], full * 1e-3, "%s: his drive into the rock" % case[4])
		SoldierSqueeze.solve(c, none, none, DELTA)
		assert_almost_eq(c.compression[0], case[3], full * 1e-3,
				"%s: the load the rock bears back" % case[4])


## The load on man 1 of a crowd of two: a man pinned at `at` against the rock `block`, stepping
## `step` along it, and a man before him to the west, driving into him with his whole strength.
func _pinned_load(block: Array[Rect2], at: Vector2, step: Vector2) -> float:
	var shove := 0.05   # wu: the presser's step, long enough that his strength caps his drive
	var c := SoldierPushBack.Crowd.new()
	c.add_group(TOUCH, block)
	c.add(at - Vector2(TOUCH + shove, 0), at - Vector2(TOUCH, 0), Vector2.ZERO, 1.0, R, ACCEL, 0, 0, false, false)
	c.pos[0] = c.start[0]   # contact took his whole step toward the pinned man
	c.add(at - step, at, Vector2.ZERO, 1.0, R, ACCEL, 0, 0, false, true)
	SoldierSqueeze.solve(c, PackedInt32Array([0, 1]), PackedInt32Array([0]), DELTA)
	return c.compression[1]


## A press on a man against a face is read where he stands, not along his step
## (SoldierSqueeze.solve): a man pinned against the west face a quarter step from its corner, by a
## man driving into him with his whole strength, steps a little along the face away from the
## corner or toward it, his step holding less of the press. The rock bears the same share of the
## rest whichever way he steps: what goes into it along the line from the rock's own corner
## (R in from the margin's corner on each face) to his centre, as a body round the corner
## bears it. Far from the corner that is all of it.
func test_a_press_into_a_face_by_its_corner_is_borne_whichever_way_he_steps_along_it() -> void:
	var s := 0.006   # wu: his step along the face, under ACCEL * DELTA^2
	var block: Array[Rect2] = [Rect2(0, 0, 40, 40)]   # its west face on x = 0, a corner at y = 0
	var away: float = _pinned_load(block, Vector2(0, s / 4.0), Vector2(0, s))
	var toward: float = _pinned_load(block, Vector2(0, s / 4.0), Vector2(0, -s))
	var far: float = _pinned_load(block, Vector2(0, 20), Vector2(0, s))
	var full: float = s / (DELTA * DELTA)   # the strength his step spends: what his legs do not hold
	assert_almost_eq(far, ACCEL + full, 1e-3 * ACCEL, "setup: far from the corner, the press and what his legs do not hold")
	var n := Vector2(-R, s / 4.0 - R)   # from the rock's corner (R, R) to his centre
	var share: float = -n.normalized().x   # the press goes east, into the face
	assert_almost_eq(away, ACCEL + full * share, 1e-3 * ACCEL, "by the corner, stepping away from it")
	assert_almost_eq(toward, away, 1e-3 * ACCEL, "by the corner, stepping toward it")


## The rock bears a press on a man by a corner of it the way it would bear it on a round body
## (SoldierSqueezeLinks.rock_into): into the rock along the line from its corner to his centre,
## so the load changes smoothly as he stands nearer the corner or past it, with no jump at the end
## of the face. Where he stands moves the line from the corner to his centre by no more than its
## own turn, at least R from the rock, so the share of the press the rock bears changes by at most
## dy / R over a move dy, and the load by at most that times what his legs do not hold. Off the
## margin by more than his roundoff he touches no rock, as off any face.
func test_a_press_on_a_man_by_a_corner_of_the_rock_changes_smoothly_with_where_he_stands() -> void:
	var s := 0.006   # wu: his step along the face, under ACCEL * DELTA^2
	var block: Array[Rect2] = [Rect2(40, 40, 40, 40)]   # its west face on x = 40, a corner at y = 40
	var r: float = PushBackRoundoff.at(Vector2(40, 40))   # his roundoff where he stands
	var full: float = s / (DELTA * DELTA)   # what his legs do not hold of the press
	var ys: Array[float] = [-r / 2.0, 0.0, r / 2.0, 2.0 * r, R / 2.0, R, 2.0 * R]
	var loads: Array[float] = []
	for y: float in ys:
		loads.append(_pinned_load(block, Vector2(40, 40 + y), Vector2(0, s)))
	for k in range(1, ys.size()):
		# Each float32 position near 40 wu rounds by up to one step of 40 / 2^23 wu, and the load sums
		# a few float32 terms, each rounding by a step of the load / 2^23.
		var ulp: float = 40.0 / 8388608.0
		var most: float = full * (ys[k] - ys[k - 1] + 2.0 * ulp) / R + 4.0 * loads[k] / 8388608.0
		assert_lte(absf(loads[k] - loads[k - 1]), most, "from y - 40 = %s to %s" % [ys[k - 1], ys[k]])
	assert_almost_eq(loads[ys.size() - 1], ACCEL + full, 1e-3 * ACCEL, "a body's width from the corner, all of it")
	assert_almost_eq(_pinned_load(block, Vector2(40, 40 - 2.0 * r), Vector2(0, s)), ACCEL, 1e-3 * ACCEL,
			"off the rock by more than his roundoff, the press alone")


## A man drives into a body only with what contact took of his own step toward it: a man stepping
## away from the man behind him, and shoved on further away by another, took none of his step
## toward that man, so he drives into him with nothing and takes no link to him.
func test_a_man_shoved_on_away_from_a_man_does_not_drive_into_him() -> void:
	var c := SoldierPushBack.Crowd.new()
	c.add_group(TOUCH, [])
	var s := 0.006   # wu: a step under ACCEL * DELTA^2
	c.add(Vector2.ZERO, Vector2(-s, 0), Vector2.ZERO, 1.0, R, ACCEL, 0, 0, false, false)
	c.add(Vector2(TOUCH, 0), Vector2(TOUCH, 0), Vector2.ZERO, 1.0, R, ACCEL, 0, 0, false, false)
	c.pos[0] = Vector2(-2.0 * s, 0)   # shoved on west as far again as he stepped
	var links: Array = SoldierSqueezeLinks.build(c, PackedInt32Array([0, 1]), PackedInt32Array([0]),
			DELTA)
	assert_eq(links[0][0], 0.0, "he drives with nothing")
	assert_eq(Array(links[1]), [], "and takes no link to the man he steps away from")


## A man felled this tick (PushBackStruck._struck sets Crowd.down, not his strength) has no legs in
## the push from then on: his step into the rock drives with nothing, and he takes and gives no
## link to a man he pressed. A press passes only between two men who still touch once contact is
## done: a man who pressed another and parted from him passes him nothing.
func test_a_felled_man_drives_with_nothing_and_a_press_passes_only_across_a_touch() -> void:
	var s := 0.006   # wu: a step under ACCEL * DELTA^2
	var none := PackedInt32Array()
	var c := SoldierPushBack.Crowd.new()
	var rock: Array[Rect2] = [Rect2(0, -50, 40, 100)]   # its west face on x = 0
	c.add_group(TOUCH, rock)
	c.add(Vector2(-s, 0), Vector2.ZERO, Vector2.ZERO, 1.0, R, ACCEL, 0, 0, false, true)
	assert_almost_eq(SoldierSqueezeLinks.build(c, none, none, DELTA)[0][0], s / (DELTA * DELTA), 1e-3,
			"setup: standing, he drives his step into the rock")
	c.down[0] = 1   # felled in a pass
	assert_eq(SoldierSqueezeLinks.build(c, none, none, DELTA)[0][0], 0.0, "felled, he drives with nothing")
	for case: Array in [[0, 0, none, "parted from him"], [1, 0, PackedInt32Array([0]), "felled, touching him"],
			[0, 1, PackedInt32Array([0]), "touching a felled man"]]:
		var p := SoldierPushBack.Crowd.new()
		p.add_group(TOUCH, [])
		p.add(Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, 1.0, R, ACCEL, 0, 0, false, false)
		p.add(Vector2(TOUCH, 0), Vector2(TOUCH, 0), Vector2.ZERO, 1.0, R, ACCEL, 0, 0, false, false)
		p.down[0] = case[0]
		p.down[1] = case[1]
		p.presses.note(0, 1, 5.0, 2)
		var links: Array = SoldierSqueezeLinks.build(p, PackedInt32Array([0, 1]), case[2], DELTA)
		assert_eq(Array(links[1]), [], "%s: he passes him no press" % case[3])


## A man whose legs have no strength (push_back_accel_mult 0: Crowd.strength 0) drives with
## nothing, but contact took his step toward the man before him, so he is in a body link, shared
## by his step in wu. He takes no link to a man he pressed (Crowd.presses), which would be shared
## by impulse, so his links are shared in one unit only (SoldierSqueezeLinks.build).
func test_a_man_with_no_strength_in_a_body_link_takes_no_press_link() -> void:
	var c := SoldierPushBack.Crowd.new()
	c.add_group(TOUCH, [])
	var s := 0.006
	c.add(Vector2(-s, 0), Vector2.ZERO, Vector2.ZERO, 1.0, R, 0.0, 0, 0, false, false)
	c.add(Vector2(TOUCH, 0), Vector2(TOUCH, 0), Vector2.ZERO, 1.0, R, ACCEL, 0, 0, false, false)
	c.add(Vector2(0, TOUCH), Vector2(0, TOUCH), Vector2.ZERO, 1.0, R, ACCEL, 0, 0, false, false)
	c.pos[0] = c.start[0]   # contact took his whole step toward man 1
	c.presses.note(0, 2, 5.0, 3)
	var links: Array = SoldierSqueezeLinks.build(c, PackedInt32Array([0, 1]), PackedInt32Array([0]),
			DELTA)
	assert_eq(links[0][0], 0.0, "setup: with no strength he drives with nothing")
	assert_eq(Array(links[1]), [0], "only his one link")
	assert_eq(Array(links[2]), [1], "the body link to the man his step went toward")
	assert_almost_eq(links[3][0], s, 1e-6, "shared by his step, in wu")
