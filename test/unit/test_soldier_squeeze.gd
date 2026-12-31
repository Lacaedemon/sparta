extends GutTest
## The press on each man (SoldierSqueeze): a file driven into a man against rock or a trunk presses
## him with its legs' push, the edge of his ground bears nothing, and the rock's faces bear a step.

const PressCrowd = preload("res://test/helpers/press_crowd.gd")
const DELTA := PressCrowd.DELTA
const R := PressCrowd.R
const TOUCH := PressCrowd.TOUCH
const ACCEL := PressCrowd.ACCEL
const PACE := PressCrowd.PACE


func test_the_press_on_a_man_pinned_against_rock_is_what_the_file_pushes() -> void:
	var rock: Array[Rect2] = [Rect2(R, -50, 40, 100)]   # he stands at its margin from the start
	for k in [1, 3, 6, 10, 15]:
		var men := PressCrowd.file(k, Vector2(0, 0), Vector2(30, 0))
		men.append(PressCrowd.Man.new(Vector2(0, 0)))
		var press: float = 0.0   # over the last second: float32 roundoff wobbles it tick to tick
		for t in range(900):
			var f: float = PressCrowd.tick(men, rock).compression[k]
			press += f / 60.0 if t >= 840 else 0.0
		assert_almost_eq(press, PressCrowd.pinned_compression(k), 0.01 * PressCrowd.pinned_compression(k), "%d men pinning him press him with their push, not more" % k)


## A man's legs hold what presses him with the strength he does not spend driving
## (SoldierSqueeze.out), and driving back against the press is holding it: pinned against rock by a
## file, he loads it as much stepping toward the file, or driving at it with all his strength.
func test_a_pinned_man_stepping_a_little_toward_the_file_loads_the_rock_as_one_standing() -> void:
	var rock: Array[Rect2] = [Rect2(R, -50, 40, 100)]
	var k := 6
	var press: Array[float] = []
	# wu/s: a step far under his strength, and a drive his strength caps
	for back: Vector2 in [Vector2.ZERO, Vector2(-0.05, 0), Vector2(-PACE, 0)]:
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
	assert_almost_eq(press[2], press[0], 0.01 * press[0], "driving back at the file with his whole strength")


## Two men driving into each other pass only to each other (SoldierSqueezePass): the press on each
## man of a file and the enemy it pins on rock is the same whichever comes first in the crowd.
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


## Trunks as broad as an old beech at `ats`, and a broad boulder far off.
func _stand(ats: Array) -> void:
	GroundField.active = GroundField.from_terrain([])
	GroundField.active.standing = StandingBodies.new()
	for at: Vector2 in ats + [Vector2(0, 300)]:
		var r: float = 20.0 if at == Vector2(0, 300) else 3.3
		GroundField.active.standing._patches.append({"rect": Rect2(at.x - 50, at.y - 50, 100, 100),
				"spacing": 100.0, "radius": r, "columns": 1, "rows": 1, "spots": PackedVector2Array([at])})


## A trunk bears a press as the rock does (PushBackHold.trunk_ways): a file of k men driven into a
## man against it presses him with their push; a step into it, 60 degrees off its centre, half;
## one along it, away from it or a step short of it (though within the boulder's reach), none.
func test_a_trunk_bears_a_press_as_the_rock_does() -> void:
	var ahead := Vector2(R + 3.3, 0)
	for k in [1, 3, 6]:
		_stand([ahead])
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
		_stand([case[0]])
		var man := PressCrowd.Man.new(Vector2.ZERO, case[1], false)
		man.vel = case[1]
		assert_almost_eq(PressCrowd.tick([man]).compression[0], case[2], 0.01 * case[2] + 1e-3, "a step %s, a trunk at %s" % [case[1], case[0]])


## A wedge of two trunks, or of a trunk and the rock, bears all of a press going between them, as a
## corner of the rock does (RockFaces.borne); a press outside it, the share going most into one. A
## man pressed by twice his strength the way `w` passes on the press his legs do not hold, ACCEL.
func test_a_wedge_of_trunks_or_of_a_trunk_and_the_rock_bears_all_of_a_press_between_them() -> void:
	var at := Vector2(40, 40)
	var face: Array[Rect2] = [Rect2(40, -60, 40, 200)]   # its west face on x = 40, he stands on it
	for wedge: Array in [[[] as Array[Rect2], -PI / 4.0, PI / 4.0], [face, 0.0, PI / 2.0]]:
		var trunks: Array = []   # where each trunk stands, its radius and his from him
		for a: float in ([wedge[1], wedge[2]] if wedge[0].is_empty() else [wedge[2]]):
			trunks.append(at + Vector2.from_angle(a) * (R + 3.3))
		_stand(trunks)
		var c := SoldierPushBack.Crowd.new()
		c.add_group(TOUCH, wedge[0])
		c.add(at, at, Vector2.ZERO, 1.0, R, ACCEL, 0, 0, false, true)
		for k in range(16):
			var w := Vector2.from_angle(TAU * float(k) / 16.0)
			var share: float = maxf(0.0, maxf(w.dot(Vector2.from_angle(wedge[1])), w.dot(Vector2.from_angle(wedge[2]))))
			if w.angle() >= wedge[1] and w.angle() <= wedge[2]:
				share = 1.0   # between them; on either edge, the dot is 1 too
			var got: Vector3 = SoldierSqueeze.out(c, 0, 0.0, 2.0 * ACCEL, w * 2.0 * ACCEL, 0.0, DELTA)
			assert_almost_eq(got.z, ACCEL * share, 1e-3 * ACCEL, "%s pressed the way %s" % ["two trunks" if wedge[0].is_empty() else "a trunk and the rock", w])
			assert_almost_eq(got.y, ACCEL - got.z, 1e-3 * ACCEL, "and he passes on the rest")


## A man standing between two files driving at him is pressed by both: by each file's push, and each
## man of one file as his fellow of the other. A man passes no press back into a man who drives
## into him (SoldierSqueezeLinks), so neither file passes back up itself, nor he into either.
func test_a_man_between_two_files_is_pressed_by_both_and_they_alike() -> void:
	var k := 10
	var men := PressCrowd.file(k, Vector2(0, 0), Vector2(30, 0))
	men.append(PressCrowd.Man.new(Vector2(0, 0)))
	men.append_array(PressCrowd.file(k, Vector2(0, 0), Vector2(-30, 0), 1))
	var c: SoldierPushBack.Crowd
	for _t in range(300):
		c = PressCrowd.tick(men)
	assert_almost_eq(c.compression[k], 2.0 * k * ACCEL, 0.01 * 2.0 * k * ACCEL, "the man between them")
	for m in range(k):
		assert_almost_eq(c.compression[k + 1 + m], c.compression[m], 0.01 * c.compression[m] + 1e-3, "man %d from the back of each file" % m)


## The residue of dropping a press link back into a man who drives into him (SoldierSqueezeLinks):
## man 0 drives passive man 2 into man 1, pinned on the rock, and man 1 steps back into man 2 by
## twice the roundoff. Man 1's load falls from 150 to 0.412. TODO(#2477): a law for the contact
## forces inside a body pressed as one would keep the press link and end this jump; none is here.
func test_a_pinned_man_stepping_back_into_the_man_pressing_him_drops_the_press() -> void:
	for g: float in [0.0, 2.0 * PushBackRoundoff.at(Vector2(40, 40))]:
		var c := SoldierPushBack.Crowd.new()
		c.add_group(TOUCH, [Rect2(40, 0, 40, 80)] as Array[Rect2])   # its west face on x = 40
		for m: Array in [[Vector2(40 - 2.0 * TOUCH, 40), Vector2(0.05, 0), 4.0 * ACCEL], [Vector2(40, 40), Vector2(-g, 0), ACCEL], [Vector2(40 - TOUCH, 40), Vector2.ZERO, ACCEL]]:
			c.add(m[0] - m[1], m[0], Vector2.ZERO, 1.0, R, m[2], 0, 0, false, c.pos.size() == 1)
			c.start[c.pos.size() - 1] = m[0]   # contact took his whole step
		c.presses.note(2, 1, 0.5, 3)
		SoldierSqueeze.solve(c, PackedInt32Array([0, 2, 2, 1]), PackedInt32Array([0, 1]), DELTA)
		assert_almost_eq(c.compression[1], 150.0 if g == 0.0 else 0.412, 1e-3, "man 1 stepping back %s" % g)


## The edge of a man's ground holds him as rock does, but it is not a body: a file driving him
## against it presses him with its own push only, and the edge adds nothing.
func test_the_edge_of_his_ground_does_not_press_him() -> void:
	var men := PressCrowd.file(10, Vector2(0, 0), Vector2(30, 0))
	men.append(PressCrowd.Man.new(Vector2(0, 0)))
	var c: SoldierPushBack.Crowd
	for _t in range(900):
		c = PressCrowd.tick(men, [], Rect2(-500, -50, 500, 100))   # he starts at the edge, as for the rock
	assert_lte(men[10].pos.x, 1e-3, "setup: the edge holds him")
	assert_almost_eq(c.compression[10], 10.0 * ACCEL, 0.01 * 10.0 * ACCEL, "he is pressed by the file alone")


## A man running at the back of a man fleeing as fast as he follows is not stopped by him, and
## presses him with nothing: a pursuit is no blow.
func test_a_man_fleeing_as_fast_as_he_is_followed_is_not_pressed() -> void:
	var men := [PressCrowd.Man.new(Vector2(-TOUCH, 0), Vector2(PACE, 0), false), PressCrowd.Man.new(Vector2.ZERO, Vector2(PACE, 0), false)]
	for m in men:
		m.vel = Vector2(PACE, 0)
	var most: float = 0.0
	for _t in range(30):
		most = maxf(most, PressCrowd.tick(men).compression[1])
	assert_eq(most, 0.0, "the man fled from is not pressed")


## A felled man carried into the rock is stopped by it, not pressed, for stopping his fall is a
## jolt; a standing man stepping into it presses on it with his legs' push.
func test_rock_stops_a_felled_man_carried_into_it_and_is_pressed_by_a_standing_one() -> void:
	for down in [true, false]:
		var c := SoldierPushBack.Crowd.new()
		var rocks: Array[Rect2] = [Rect2(R, -50, 40, 100).grow(R)]
		c.add_group(TOUCH, rocks)
		var v := Vector2(60.0, 0)
		c.add(Vector2.ZERO, v * DELTA, v, 1.0, R, ACCEL, 0, 0, false, true, down, PACE, Vector2.ZERO, ACCEL)
		PushBackSettle.settle(c, DELTA)
		assert_almost_eq(c.compression[0], 0.0 if down else ACCEL, 1e-3, "down %s: the rock is pressed with what his legs push into it" % down)


## A man's step into the rock is read on every face he stands against, each axis alone
## (PushBackHold.rock_into), whatever way the rock held him off this tick: in the hollow corner
## where two rects meet, the two faces bear his whole step into it; one face bears what goes into
## it; carried off the face it held him off, the rock bears none. The rock bears his drive back.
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
		[Vector2(0, 0), Vector2.ZERO, Vector2(s, s) / sqrt(2.0), full / sqrt(2.0), full / sqrt(2.0), "in the corner, slanting along a face"],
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
## read the same whatever rects make up the rock: an edge lying against another rect is a seam and
## bears nothing; inside the rock, the nearest face bears his step; just off a corner, by more than
## his roundoff, nothing does; the two faces of a corner bear as one.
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
		# Push-out puts him out of a corner of the rock across one face, so its two faces bear as one.
		[block, Vector2(0, 0), Vector2(s, s) / rot, slant, "on a corner of the rock: into it"],
		[block, Vector2(0, s / 4.0), Vector2(s, 0), full / 4.0, "by a corner of the rock: into one face as deep as the other lies"],
		[block, off_corner, Vector2(-s, -s) / rot, 0.0, "just off a corner: into it"],
		[block, off_corner + Vector2(-1e-4, 0), Vector2(-s, -s) / rot, slant, "just off the south face by a corner: into the corner"],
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
		assert_almost_eq(c.compression[0], case[3], full * 1e-3, "%s: the load the rock bears back" % case[4])


## A trunk he touches does not change how the rock reads his step (SoldierSqueezeLinks.build): the
## faces read it as for the rock alone, the trunk as a round body, and the more of the two counts.
## On a corner of the rock, a slant into it still puts 1/sqrt(2) of his step into the rock with a
## trunk beside him; a step into the trunk, the trunk bears it all. A slant into the wedge of a face
## and a trunk drives with the larger single reading, 1/sqrt(2) of his step for a square wedge,
## where a hollow of the rock reads all of it.
## TODO(#2511): read the drive into the wedge as the press reads it.
func test_a_trunk_beside_him_does_not_change_how_the_rock_reads_his_step() -> void:
	var s := 0.006   # wu: his step's length, under ACCEL * DELTA^2
	var full: float = s / (DELTA * DELTA)
	var rot := sqrt(2.0)
	var block: Array[Rect2] = [Rect2(0, 0, 40, 40)]
	var west := Vector2(-(R + 3.3), 0)   # a trunk touching him, west of the corner he stands on
	var on_face := Vector2(0, 20)   # on the west face, with a trunk touching him from the north
	for case: Array in [[Vector2(s, s) / rot, full / rot, "a slant into the corner", Vector2.ZERO, west],
			[Vector2(s, 0), 0.0, "along one face past the other", Vector2.ZERO, west],
			[Vector2(-s, 0), full, "straight into the trunk", Vector2.ZERO, west],
			[Vector2(s, -s) / rot, full / rot, "a slant into the wedge of a face and a trunk", on_face,
					on_face - Vector2(0, R + 3.3)]]:
		_stand([case[4]])
		var c := SoldierPushBack.Crowd.new()
		c.add_group(TOUCH, block)
		c.add(case[3] - case[0], case[3], Vector2.ZERO, 1.0, R, ACCEL, 0, 0, false, true)
		var none := PackedInt32Array()
		var drive: float = SoldierSqueezeLinks.build(c, none, none, DELTA)[0][0]
		assert_almost_eq(drive, case[1], full * 1e-3, "%s, a trunk beside him: his drive" % case[2])


## (the load on man 2, the rock's on man 1, and all that presses and drives man 1): man 1 at `at`
## against `block` steps `st`, and `g` on the way `dir` toward man 2 beyond him if `beyond`, as
## contact took it; man 0 drives into him that way with his whole strength.
func _borne(block: Array[Rect2], at: Vector2, st: Vector2, dir: Vector2, g: float, beyond: bool) -> Vector3:
	var c := SoldierPushBack.Crowd.new()
	c.add_group(TOUCH, block)
	c.add(at - dir * (TOUCH + 0.05), at - dir * TOUCH, Vector2.ZERO, 1.0, R, ACCEL, 0, 0, false, false)
	c.pos[0] = c.start[0]   # contact took his whole step toward man 1
	c.add(at - st - dir * g, at, Vector2.ZERO, 1.0, R, ACCEL, 0, 0, false, true)
	c.start[1] += dir * g
	c.add(at + dir * TOUCH, at + dir * TOUCH, Vector2.ZERO, 1.0, R, ACCEL, 0, 0, false, false)
	c.presses.note(1, 2, 5.0, 3)
	var pairs := PackedInt32Array([0, 1, 1, 2])
	var touching := PackedInt32Array([0, 1] if beyond else [0])
	var drive: float = SoldierSqueezeLinks.build(c, pairs, touching, DELTA)[0][1]
	SoldierSqueeze.solve(c, pairs, touching, DELTA)
	var own: Vector2 = c.step[1]   # as float32 positions round it
	own -= dir * minf(0.0, own.dot(dir))   # a step back against the press spends no strength
	var pressed: float = c.compression[0]
	var held: float = minf(pressed, ACCEL - minf(ACCEL, own.length() / (DELTA * DELTA)))
	return Vector3(c.compression[2], c.compression[1] - pressed - c.compression[2], drive + pressed - held)


## A press on a man by a corner is read where he stands, not along his step: stepping along the face
## either way, the rock bears the same share, along the line from its own corner to his centre.
func test_a_press_into_a_face_by_its_corner_is_borne_whichever_way_he_steps_along_it() -> void:
	var s := 0.006   # wu: his step along the face, under ACCEL * DELTA^2
	var block: Array[Rect2] = [Rect2(0, 0, 40, 40)]   # its west face on x = 0, a corner at y = 0
	var away: float = _borne(block, Vector2(0, s / 4.0), Vector2(0, s), Vector2.RIGHT, 0.0, false).y
	var toward: float = _borne(block, Vector2(0, s / 4.0), Vector2(0, -s), Vector2.RIGHT, 0.0, false).y
	var far: float = _borne(block, Vector2(0, 20), Vector2(0, s), Vector2.RIGHT, 0.0, false).y
	var full: float = s / (DELTA * DELTA)   # the strength his step spends: what his legs do not hold
	assert_almost_eq(far, full, 1e-3 * ACCEL, "setup: far from the corner, what his legs do not hold of the press")
	var n := Vector2(-R, s / 4.0 - R)   # from the rock's corner (R, R) to his centre
	var share: float = -n.normalized().x   # the press goes east, into the face
	assert_almost_eq(away, full * share, 1e-3 * ACCEL, "by the corner, stepping away from it")
	assert_almost_eq(toward, away, 1e-3 * ACCEL, "by the corner, stepping toward it")


## The rock bears a press by a corner as on a round body (RockFaces.toward), so the load changes
## smoothly with where he stands: the line from the corner to his centre, at least R long, turns by
## at most dy / R over a move dy. Off the margin by more than his roundoff he touches no rock.
func test_a_press_on_a_man_by_a_corner_of_the_rock_changes_smoothly_with_where_he_stands() -> void:
	var s := 0.006   # wu: his step along the face, under ACCEL * DELTA^2
	var block: Array[Rect2] = [Rect2(40, 40, 40, 40)]   # its west face on x = 40, a corner at y = 40
	var r: float = PushBackRoundoff.at(Vector2(40, 40))   # his roundoff where he stands
	var full: float = s / (DELTA * DELTA)   # what his legs do not hold of the press
	var ys: Array[float] = [-r / 2.0, 0.0, r / 2.0, 2.0 * r, R / 2.0, R, 2.0 * R]
	var loads: Array[float] = []
	for y: float in ys:
		loads.append(_borne(block, Vector2(40, 40 + y), Vector2(0, s), Vector2.RIGHT, 0.0, false).y)
	var ulp: float = 40.0 / 8388608.0   # float32 rounds a place near 40 wu, and the load's terms by load / 2^23
	for k in range(1, ys.size()):
		var most: float = full * (ys[k] - ys[k - 1] + 2.0 * ulp) / R + 4.0 * loads[k] / 8388608.0
		assert_lte(absf(loads[k] - loads[k - 1]), most, "from y - 40 = %s to %s" % [ys[k - 1], ys[k]])
	assert_almost_eq(loads[ys.size() - 1], full, 1e-3 * ACCEL, "a body's width from the corner, all of it")
	assert_almost_eq(_borne(block, Vector2(40, 40 - 2.0 * r), Vector2(0, s), Vector2.RIGHT, 0.0, false).y, 0.0, 1e-3 * ACCEL, "off the rock by more than his roundoff, none of it")
	# A step into the corner is borne on one face, as push-out ends it, with no jump along either face.
	var d := Vector2(s, s) / sqrt(2.0)
	for y: float in ys:
		for at: Vector2 in [Vector2(40, 40 + y), Vector2(40 + y, 40)]:
			var c := SoldierPushBack.Crowd.new()
			c.add_group(TOUCH, block)
			c.add(at - d, at, Vector2.ZERO, 1.0, R, ACCEL, 0, 0, false, true)
			var drive: float = SoldierSqueezeLinks.build(c, PackedInt32Array(), PackedInt32Array(), DELTA)[0][0]
			assert_almost_eq(drive, full / sqrt(2.0), 1e-3 * full, "a step into the corner at %s" % (at - Vector2(40, 40)))


## A man drives into a body only with what contact took of his own step toward it: one stepping
## away from a man, and shoved on further away, drives into him with nothing and takes no link.
func test_a_man_shoved_on_away_from_a_man_does_not_drive_into_him() -> void:
	var c := SoldierPushBack.Crowd.new()
	c.add_group(TOUCH, [])
	var s := 0.006   # wu: a step under ACCEL * DELTA^2
	c.add(Vector2.ZERO, Vector2(-s, 0), Vector2.ZERO, 1.0, R, ACCEL, 0, 0, false, false)
	c.add(Vector2(TOUCH, 0), Vector2(TOUCH, 0), Vector2.ZERO, 1.0, R, ACCEL, 0, 0, false, false)
	c.pos[0] = Vector2(-2.0 * s, 0)   # shoved on west as far again as he stepped
	var links: Array = SoldierSqueezeLinks.build(c, PackedInt32Array([0, 1]), PackedInt32Array([0]), DELTA)
	assert_eq(links[0][0], 0.0, "he drives with nothing")
	assert_eq(Array(links[1]), [], "and takes no link to the man he steps away from")


## A man felled this tick (Crowd.down) has no legs in the push: his step into the rock drives with
## nothing, and he takes and gives no press link. A press passes only across a touch.
func test_a_felled_man_drives_with_nothing_and_a_press_passes_only_across_a_touch() -> void:
	var s := 0.006   # wu: a step under ACCEL * DELTA^2
	var none := PackedInt32Array()
	var c := SoldierPushBack.Crowd.new()
	c.add_group(TOUCH, [Rect2(0, -50, 40, 100)] as Array[Rect2])   # its west face on x = 0
	c.add(Vector2(-s, 0), Vector2.ZERO, Vector2.ZERO, 1.0, R, ACCEL, 0, 0, false, true)
	assert_almost_eq(SoldierSqueezeLinks.build(c, none, none, DELTA)[0][0], s / (DELTA * DELTA), 1e-3, "setup: standing, he drives his step into the rock")
	c.down[0] = 1   # felled in a pass
	assert_eq(SoldierSqueezeLinks.build(c, none, none, DELTA)[0][0], 0.0, "felled, he drives with nothing")
	for case: Array in [[0, 0, none, "parted from him"], [1, 0, PackedInt32Array([0]), "felled, touching him"], [0, 1, PackedInt32Array([0]), "touching a felled man"]]:
		var p := SoldierPushBack.Crowd.new()
		p.add_group(TOUCH, [])
		p.add(Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, 1.0, R, ACCEL, 0, 0, false, false)
		p.add(Vector2(TOUCH, 0), Vector2(TOUCH, 0), Vector2.ZERO, 1.0, R, ACCEL, 0, 0, false, false)
		p.down[0] = case[0]
		p.down[1] = case[1]
		p.presses.note(0, 1, 5.0, 2)
		var links: Array = SoldierSqueezeLinks.build(p, PackedInt32Array([0, 1]), case[2], DELTA)
		assert_eq(Array(links[1]), [], "%s: he passes him no press" % case[3])


## A man with no strength drives with nothing, but is in the body link his step made and the press
## link to the man he pressed, both shared in impulse.
func test_a_man_with_no_strength_is_in_his_body_link_and_his_press_link() -> void:
	var c := SoldierPushBack.Crowd.new()
	c.add_group(TOUCH, [])
	var s := 0.006
	c.add(Vector2(-s, 0), Vector2.ZERO, Vector2.ZERO, 1.0, R, 0.0, 0, 0, false, false)
	c.add(Vector2(TOUCH, 0), Vector2(TOUCH, 0), Vector2.ZERO, 1.0, R, ACCEL, 0, 0, false, false)
	c.add(Vector2(0, TOUCH), Vector2(0, TOUCH), Vector2.ZERO, 1.0, R, ACCEL, 0, 0, false, false)
	c.pos[0] = c.start[0]   # contact took his whole step toward man 1
	c.presses.note(0, 2, 5.0, 3)
	var links: Array = SoldierSqueezeLinks.build(c, PackedInt32Array([0, 1, 0, 2]), PackedInt32Array([0, 1]), DELTA)
	assert_eq(links[0][0], 0.0, "setup: with no strength he drives with nothing")
	assert_eq(Array(links[1]), [0, 0], "his two links")
	assert_eq(Array(links[2]), [1, 2], "to the man his step went toward, and the man he pressed")
	assert_almost_eq(links[3][0], s / DELTA, 1e-4, "the first in the impulse taking his step took")
	assert_eq(links[3][1], 5.0, "the second in the impulse parting them")


## A man's drive into the rock is borne by the rock (SoldierSqueezePass): a man beside him that
## his step only grazes bears no more than that step drives with.
func test_a_step_into_the_rock_grazing_a_man_beside_him_is_borne_by_the_rock() -> void:
	var s := 0.006   # wu: his step into the face, under ACCEL * DELTA^2
	var full: float = s / (DELTA * DELTA)
	var graze := 1e-4   # wu: how far his step goes toward the man beside him
	var loads: Array[Vector2] = []
	for slant: float in [0.0, graze]:
		var c := SoldierPushBack.Crowd.new()
		c.add_group(TOUCH, [Rect2(0, -50, 40, 100)] as Array[Rect2])   # its west face on x = 0
		c.add(Vector2(-s, 0), Vector2(0, slant), Vector2.ZERO, 1.0, R, ACCEL, 0, 0, false, true)
		c.pos[0] = Vector2.ZERO   # the man beside him took his step toward him
		c.add(Vector2(0, TOUCH), Vector2(0, TOUCH), Vector2.ZERO, 1.0, R, ACCEL, 0, 0, false, false)
		SoldierSqueeze.solve(c, PackedInt32Array([0, 1]), PackedInt32Array([0]), DELTA)
		loads.append(Vector2(c.compression[0], c.compression[1]))
	assert_almost_eq(loads[0].x, full, 1e-3 * full, "setup: straight into the face, the rock bears his drive")
	assert_eq(loads[0].y, 0.0, "setup: and the man beside him bears nothing")
	assert_almost_eq(loads[1].x, full, 1e-3 * full, "slanting, the rock and the man beside him bear his drive")
	assert_lte(loads[1].y, graze / (DELTA * DELTA), "the man beside him, no more than his step into him drives with")


## The rock bears no more of a press than the whole of it (RockFaces.borne), inside a corner or
## where a short end of one rect meets another.
func test_the_rock_bears_no_more_of_a_press_than_the_whole_of_it() -> void:
	var inside: Array[Rect2] = [Rect2(0, 0, 40, 40)]
	var stub: Array[Rect2] = [Rect2(10, 10, 40, 40).grow(R), Rect2(12, 50, 40, 40).grow(R)]
	for case: Array in [[inside, Vector2(1, 1), Vector2(1, 1)], [stub, Vector2(7.5, 54.5), Vector2(1, -1)]]:
		var c := SoldierPushBack.Crowd.new()
		c.add_group(TOUCH, case[0])
		c.add(case[1], case[1], Vector2.ZERO, 1.0, R, ACCEL, 0, 0, false, true)
		assert_almost_eq(PushBackHold.rock_into(c, 0, case[2].normalized(), true), 1.0, 1e-6, "standing at %s, pressed the way %s" % [case[1], case[2]])


## Two presses on a man on the rock from either side along its face push him into it with only what
## is left of them together (SoldierSqueeze.out): past his legs' hold, none, whichever side man 0 is.
func test_two_presses_from_either_side_along_the_face_put_nothing_into_the_rock() -> void:
	for eps: float in [-1e-4, 0.0, 1e-4]:   # wu: how far south of the face's line man 0 stands
		var c := SoldierPushBack.Crowd.new()
		c.add_group(TOUCH, [Rect2(-50, -40, 100, 40)] as Array[Rect2])   # its south face on y = 0
		for at: Vector2 in [Vector2(-TOUCH, eps), Vector2(TOUCH, 0)]:   # contact took each one's step
			c.add(at * 1.1, at, Vector2.ZERO, 1.0, R, 10.0 * ACCEL, 0, 0, false, false)
			c.pos[c.pos.size() - 1] = at * 1.1
		c.add(Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, 1.0, R, ACCEL, 0, 0, false, true)
		SoldierSqueeze.solve(c, PackedInt32Array([0, 2, 1, 2]), PackedInt32Array([0, 1]), DELTA)
		assert_almost_eq(c.compression[2], 20.0 * ACCEL, 1e-2, "man 0 %s wu off the face's line" % eps)


## A man pressed against the rock passes on all the press his legs do not hold, and his drive, to
## the man beyond him and the rock, and the rock alone bears no more (SoldierSqueeze), whatever his
## step into the rock, the way he is pressed, where he stands by a corner, and his step into the man
## beyond. No load jumps between neighbouring cases by more than the change in his step (twice: his
## drive and his legs' hold), or in it toward the rock as he moves, the turn of the line from a
## corner (as the corner test above bounds it), and his roundoff where his drive starts.
func test_a_man_pressed_by_the_rock_passes_on_all_of_it_and_no_load_jumps() -> void:
	var s := 0.006   # wu: a step under ACCEL * DELTA^2
	var block: Array[Rect2] = [Rect2(40, 40, 40, 40)]   # its west face on x = 40, a corner at y = 40
	var r: float = PushBackRoundoff.at(Vector2(40, 40))
	var ys: Array[float] = [0.0, r / 2.0, 2.0 * r, R / 2.0, R, 2.0 * R]
	var depths: Array[float] = [-2.0 * r, -r, 0.0, r / 2.0, r, 1.5 * r, 2.0 * r, 4.0 * r, s]
	var bad: Array[String] = []
	for k in range(64):   # into the west face or the north, toward the man beyond or not, 8 ways, beyond
		var face := Vector2(1, 0) if k % 2 == 0 else Vector2(0, 1)
		var g: float = s * float(k / 2 % 2)
		var dir := Vector2.from_angle(PI / 4.0 * float(k / 4 % 8))
		var loads := {}
		for i in range(ys.size()):
			for j in range(depths.size()):
				var got: Vector3 = _borne(block, Vector2(40, 40) + Vector2(face.y, face.x) * ys[i], face * depths[j], dir, g, k >= 32)
				var ulp: float = 8.0 * (got.z + ACCEL) / 8388608.0   # float32 rounding in a sum of a few loads
				var at := "face %s, g %s, way %s, beyond %s, y %s, depth %s" % [face, g, dir, k >= 32, ys[i], depths[j]]
				if (k >= 32 and absf(got.x + got.y - got.z) > ulp) or got.y < -ulp or got.y > got.z + ulp:
					bad.append("%s: beyond %s, rock %s, of %s" % [at, got.x, got.y, got.z])
				loads[Vector2i(i, j)] = got
				for o: Vector2i in [Vector2i(i - 1, j), Vector2i(i, j - 1)]:
					if not loads.has(o) or (o.y != j and depths[j] == s):
						continue
					var dy: float = ys[i] - ys[o.x]
					var most: float = got.z * dy / R + ulp + (minf(dy, absf(depths[j]) + g) + 2.0 * (depths[j] - depths[o.y]) + PushBackRoundoff.at(Vector2(40, 40 + R + R))) / (DELTA * DELTA)
					if absf(got.x - loads[o].x) > most or absf(got.y - loads[o].y) > most:
						bad.append("%s: jumps from %s to %s, more than %s" % [at, loads[o], got, most])
	assert_eq(bad.size(), 0, "\n".join(bad))


## ([the load on each man beyond man 1], all that presses and drives man 1): man 1 at (40, 40)
## steps `st` toward the men touching him the ways `ways`, as contact took it, and pressed man 2,
## east of him, by impulse `j`; man 0 drives into him from the west with twice his strength.
func _fan(st: Vector2, ways: Array[Vector2], j: float) -> Array:
	var at := Vector2(40, 40)
	var c := SoldierPushBack.Crowd.new()
	c.add_group(TOUCH, [])
	c.add(at - Vector2(TOUCH + 0.05, 0), at - Vector2(TOUCH, 0), Vector2.ZERO, 1.0, R, 2.0 * ACCEL, 0, 0, false, false)
	c.pos[0] = c.start[0]   # contact took his whole step toward man 1
	c.add(at - st, at, Vector2.ZERO, 1.0, R, ACCEL, 0, 0, false, false)
	c.start[1] = at
	var pairs := PackedInt32Array([0, 1])
	for w: Vector2 in [Vector2.RIGHT] + ways:
		c.add(at + w * TOUCH, at + w * TOUCH, Vector2.ZERO, 1.0, R, ACCEL, 0, 0, false, false)
		pairs.append_array([1, c.pos.size() - 1])
	c.presses.note(1, 2, j, c.pos.size())
	var touching := PackedInt32Array(range(pairs.size() / 2))
	var drive: float = SoldierSqueezeLinks.build(c, pairs, touching, DELTA)[0][1]
	SoldierSqueeze.solve(c, pairs, touching, DELTA)
	var own: Vector2 = c.step[1]   # as float32 positions round it
	own -= Vector2.RIGHT * minf(0.0, own.x)   # a step back against the press spends no strength
	var held: float = minf(c.compression[0], ACCEL - minf(ACCEL, own.length() / (DELTA * DELTA)))
	return [c.compression.slice(2), drive + c.compression[0] - held]


## A man pressed into men beyond him passes on all he does not hold to all of them, and to the man
## he pressed (Crowd.presses) as well as to those his step goes into, however many and wherever they
## stand, one he only grazes among them. As his step grows, each link's share moves by no more than
## the step's change in impulse (or his roundoff, where a link starts) over the impulse of the link
## to the man he pressed, and what he passes by no more than twice the step's change (his drive and
## his legs' hold) and his roundoff, where his drive starts.
func test_a_man_pressed_into_men_beyond_him_passes_it_to_them_all_and_no_load_jumps() -> void:
	var s := 0.006   # wu: a step under ACCEL * DELTA^2
	var r: float = PushBackRoundoff.at(Vector2(40, 40))
	var gs: Array[float] = [0.0, r / 2.0, r, 1.5 * r, 2.0 * r, 4.0 * r, s / 4.0, s]
	var j := 0.5   # the impulse he pressed man 2 with: about what a step of 0.008 wu takes
	var bad: Array[String] = []
	for k in range(9):   # his step's way, from north round east to south
		var way := Vector2.from_angle(PI / 8.0 * float(k) - PI / 2.0)
		for fan: Array in [[0.0], [-PI / 4.0, 0.0, PI / 4.0], [0.0, PI * 85.0 / 180.0], [-PI / 4.0, PI / 4.0, PI * 88.0 / 180.0]]:
			var ways: Array[Vector2] = []   # none behind him, by man 0, nor on man 2
			for a: float in fan:
				var w: Vector2 = way.rotated(a)
				if w.x > -0.5 and absf(w.angle()) > PI / 6.0:
					ways.append(w)
			var last: Array = []
			for i in range(gs.size()):
				var got: Array = _fan(way * gs[i], ways, j)
				var loads: PackedFloat32Array = got[0]
				var ulp: float = 8.0 * (got[1] + 2.0 * ACCEL) / 8388608.0   # float32 rounding in a sum of a few loads
				var at := "way %s, men %s, step %s" % [way, ways, gs[i]]
				var sum: float = 0.0
				for f in loads:
					sum += f
				if absf(sum - got[1]) > ulp or Array(loads).min() < -ulp:
					bad.append("%s: they bear %s, of %s" % [at, loads, got[1]])
				if i > 0:
					var dg: float = gs[i] - gs[i - 1] + r
					var most: float = (dg + gs[i] - gs[i - 1]) / (DELTA * DELTA) + got[1] * (loads.size() + 1) * dg / (DELTA * j) + ulp
					for m in range(loads.size()):
						if absf(loads[m] - last[0][m]) > most:
							bad.append("%s: man %d's load jumps from %s to %s, more than %s" % [at, m + 2, last[0][m], loads[m], most])
				last = got
	assert_eq(bad.size(), 0, "\n".join(bad))
