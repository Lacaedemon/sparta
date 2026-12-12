extends GutTest
## Body contact between soldiers (SoldierPushBack): a man stops short of his comrades of his own
## accord, no two bodies overlap whatever either man steers for, a pressed man pushes back with his
## own strength, and each man's compression (the force pressed on him, rock included) is noted.

const DELTA := 1.0 / 60.0
const R := 4.5            # a foot soldier's body radius, wu
const TOUCH := 2.0 * R
const MASS := 1.0
const ACCEL := 30.0       # a foot soldier's body acceleration, wu/s^2
const STRENGTH := MASS * ACCEL
const TICKS := 240
## What the solver's last pass may leave of an overlap in a press several men deep, wu (0.5 mm):
## its passes are a convergence count, so a deep press settles to within this, not to zero.
const SLACK := 0.01

var _iterations: int = SoldierPushBack.ITERATIONS


func before_each() -> void:
	_iterations = SoldierPushBack.iterations
	SoldierPushBack.iterations = SoldierPushBack.ITERATIONS


func after_each() -> void:
	SoldierPushBack.iterations = _iterations


## A man of the crowd: where he stands, and how he drives (`drive`, a velocity he walks at).
class Man:
	var pos: Vector2
	var vel: Vector2 = Vector2.ZERO
	var drive: Vector2 = Vector2.ZERO
	var stops: bool = true
	var strength: float = STRENGTH
	var team: int = 0
	var group: int = 0

	func _init(p: Vector2, d: Vector2 = Vector2.ZERO, s: bool = true) -> void:
		pos = p
		drive = d
		stops = s


## One tick for `men`: each steps his own velocity toward his drive at ACCEL, as a body step does,
## then the crowd resolves contact. `rocks`, the drawn block rects, grown by R for the backstop.
## Returns the crowd as resolved (its compression read off it).
func _tick(men: Array, rocks: Array[Rect2] = []) -> SoldierPushBack.Crowd:
	var c := SoldierPushBack.Crowd.new()
	var grown: Array[Rect2] = []
	for r in rocks:
		grown.append(r.grow(R))
	c.add_group(TOUCH, grown)
	c.add_group(TOUCH, grown)
	for m: Man in men:
		var v: Vector2 = m.vel.move_toward(m.drive, ACCEL * DELTA)
		var held: bool = not rocks.is_empty() and not PathField.inside_any_rect(m.pos, rocks)
		c.add(m.pos, m.pos + v * DELTA, m.vel, v, ACCEL * DELTA, MASS, R, m.strength, m.team,
				m.group, m.stops, held)
	SoldierPushBack.settle(c, DELTA)
	for k in range(men.size()):
		men[k].pos = c.pos[k]
		men[k].vel = c.vel[k]
	return c


func _closest(men: Array) -> float:
	var best: float = INF
	for a in range(men.size()):
		for b in range(a + 1, men.size()):
			best = minf(best, men[a].pos.distance_to(men[b].pos))
	return best


# --- stopping short ---------------------------------------------------------------------------

func test_a_man_walking_at_a_standing_comrade_stops_short_of_his_body() -> void:
	var walker := Man.new(Vector2(0, 0), Vector2(40, 0))
	var stander := Man.new(Vector2(30, 0))
	var men := [walker, stander]
	var most := 0.0
	var closest := INF
	for _t in range(TICKS):
		var c := _tick(men)
		closest = minf(closest, _closest(men))
		most = maxf(most, maxf(c.compression[0], c.compression[1]))
	assert_almost_eq(closest, TOUCH, 1e-3, "he walks up to the man and stops at his body")
	assert_almost_eq(stander.pos.x, 30.0, 1e-4, "the man he stopped short of was never pushed")
	assert_eq(most, 0.0, "a man who stops short of another presses on no one")
	assert_almost_eq(walker.vel.x, 0.0, 1e-4, "he stands, not walking on into the man")


## Contact moves his body at once, but his speed changes only as his legs change it: a man running
## into a comrade is held off his body on the tick he meets it and sheds his speed at his own
## braking, never faster.
func test_a_man_held_off_a_body_sheds_his_speed_only_as_his_legs_brake() -> void:
	var runner := Man.new(Vector2(0, 0), Vector2(60, 0))
	runner.vel = Vector2(60, 0)
	var stander := Man.new(Vector2(TOUCH + 0.5, 0))
	var men := [runner, stander]
	var worst := 0.0
	for _t in range(TICKS):
		var before: Vector2 = runner.vel
		_tick(men)
		worst = maxf(worst, (runner.vel - before).length())
		assert_gte(_closest(men), TOUCH - SLACK, "his body never goes into the man's")
	assert_lte(worst, ACCEL * DELTA + 1e-4, "no tick changes his speed past his legs' braking")
	assert_almost_eq(runner.vel.x, 0.0, 1e-4, "he has come to a stand")


func test_a_man_follows_a_comrade_walking_away_without_stopping() -> void:
	var leader := Man.new(Vector2(TOUCH, 0), Vector2(30, 0))
	leader.vel = Vector2(30, 0)
	var follower := Man.new(Vector2(0, 0), Vector2(30, 0))
	follower.vel = Vector2(30, 0)
	var men := [leader, follower]
	for _t in range(60):
		_tick(men)
	assert_almost_eq(follower.pos.x, 30.0, 1e-3, "he keeps step behind a man drawing away as fast")
	assert_almost_eq(leader.pos.x - follower.pos.x, TOUCH, 1e-3, "touching, never inside him")


func test_a_man_goes_round_a_comrade_across_his_way() -> void:
	var walker := Man.new(Vector2(0, 0), Vector2(30, 10))
	var stander := Man.new(Vector2(TOUCH, 0))
	var men := [walker, stander]
	for _t in range(120):
		_tick(men)
	assert_gt(walker.pos.y, 10.0, "he slides along the man's body instead of standing stuck")
	assert_gte(_closest(men), TOUCH - SLACK, "and never into it")


func test_a_man_does_not_stop_short_of_a_foe() -> void:
	var walker := Man.new(Vector2(0, 0), Vector2(30, 0))
	var foe := Man.new(Vector2(30, 0))
	foe.team = 1
	foe.group = 1
	var men := [walker, foe]
	var most := 0.0
	for _t in range(TICKS):
		var c := _tick(men)
		most = maxf(most, c.compression[1])
	assert_gt(most, 0.0, "he closes on a foe until their bodies meet, and presses him")
	assert_gte(_closest(men), TOUCH - SLACK, "yet no body goes into the other")


# --- no overlap, whatever a man steers for -----------------------------------------------------

func test_a_man_driven_into_another_never_enters_his_body() -> void:
	var driven := Man.new(Vector2(0, 0), Vector2(60, 0), false)
	var stander := Man.new(Vector2(TOUCH + 1.0, 0))
	var men := [driven, stander]
	var closest := INF
	for _t in range(TICKS):
		_tick(men)
		closest = minf(closest, _closest(men))
	assert_gte(closest, TOUCH - SLACK, "his body stops at the other man's")


func test_coincident_bodies_are_parted() -> void:
	var a := Man.new(Vector2(5, 5))
	var b := Man.new(Vector2(5, 5))
	var men := [a, b]
	_tick(men)
	assert_almost_eq(_closest(men), TOUCH, 1e-3, "two bodies on one point stand touching after")


# --- push back ---------------------------------------------------------------------------------

## A man standing is shoved by one comrade driven at him who does not stop short (a man of a block
## in the press): of equal strength, he holds his ground.
func test_a_man_holds_his_ground_against_a_push_no_stronger_than_his_own() -> void:
	var pusher := Man.new(Vector2(-TOUCH, 0), Vector2(30, 0), false)
	var stander := Man.new(Vector2(0, 0))
	var men := [pusher, stander]
	var c: SoldierPushBack.Crowd
	for _t in range(TICKS):
		c = _tick(men)
	assert_almost_eq(stander.pos.x, 0.0, 1e-3, "he does not give ground")
	assert_almost_eq(c.compression[1], STRENGTH, STRENGTH * 0.05,
			"pressed with the force the pusher drives with")


## A file of three driven men presses one standing man: his push back holds one of them, not all
## three, so he gives ground, and he is pressed with more than any one man of the file drives with.
func test_a_file_pressing_a_man_piles_up_and_he_gives_ground() -> void:
	var men := []
	for k in range(3):
		men.append(Man.new(Vector2(-TOUCH * (3 - k), 0), Vector2(30, 0), false))
	var stander := Man.new(Vector2(0, 0))
	men.append(stander)
	var c: SoldierPushBack.Crowd
	var closest := INF
	for _t in range(TICKS):
		c = _tick(men)
		closest = minf(closest, _closest(men))
	assert_gt(stander.pos.x, 1.0, "he is pushed back by a file stronger than he is")
	assert_gt(c.compression[3], 1.5 * STRENGTH, "the file's push piles up on him")
	assert_gte(closest, TOUCH - SLACK, "and no body of the file goes into another")


## A man who has stopped short still pushes back: stopping does not switch his push off. He
## steers toward the man shoving him (to keep his place) and has stopped short of him; he holds
## his ground as a man standing does, and is pressed with the shove.
func test_a_man_stopped_short_still_pushes_back() -> void:
	var pusher := Man.new(Vector2(-TOUCH, 0), Vector2(30, 0), false)
	var stopped := Man.new(Vector2(0, 0), Vector2(-30, 0))
	var men := [pusher, stopped]
	var c: SoldierPushBack.Crowd
	for _t in range(TICKS):
		c = _tick(men)
	assert_almost_eq(stopped.pos.x, 0.0, 1e-3, "he holds his ground against a push his own size")
	assert_almost_eq(c.compression[1], STRENGTH, STRENGTH * 0.05, "and is pressed with it")


## A man between a foe pressing him and comrades standing behind him: pressed between men, with no
## rock, none of the three bodies overlaps and the man in the middle is pressed from both sides.
func test_a_man_pressed_between_a_foe_and_his_comrades_is_compressed_not_overlapped() -> void:
	var foe := Man.new(Vector2(-TOUCH, 0), Vector2(30, 0), false)
	foe.team = 1
	foe.group = 1
	var foe2 := Man.new(Vector2(-2.0 * TOUCH, 0), Vector2(30, 0), false)
	foe2.team = 1
	foe2.group = 1
	var middle := Man.new(Vector2(0, 0))
	var behind := Man.new(Vector2(TOUCH, 0))
	var men := [foe2, foe, middle, behind]
	var c: SoldierPushBack.Crowd
	var closest := INF
	for _t in range(TICKS):
		c = _tick(men)
		closest = minf(closest, _closest(men))
	assert_gte(closest, TOUCH - SLACK, "no body overlaps another")
	assert_gt(c.compression[2], 1.5 * STRENGTH, "the man in the middle carries the two foes' push")
	assert_gt(c.compression[3], 0.0, "and the comrade behind him takes it too")


# --- rock --------------------------------------------------------------------------------------

func test_a_man_pressed_against_rock_stays_out_of_it_and_feels_it() -> void:
	var rock: Array[Rect2] = [Rect2(TOUCH, -50, 40, 100)]
	var pusher := Man.new(Vector2(-TOUCH, 0), Vector2(30, 0), false)
	var pinned := Man.new(Vector2(0, 0))
	var men := [pusher, pinned]
	var c: SoldierPushBack.Crowd
	for _t in range(TICKS):
		c = _tick(men, rock)
	assert_lte(pinned.pos.x, TOUCH - R + 1e-3, "his body stops at the rock's face")
	assert_gte(_closest(men), TOUCH - SLACK, "and the man behind does not go into him")
	assert_gt(c.compression[1], 0.0, "the rock and the man behind press him between them")


func test_a_man_inside_the_drawn_rock_when_the_tick_began_is_left_alone() -> void:
	var rock: Array[Rect2] = [Rect2(-10, -10, 20, 20)]
	var inside := Man.new(Vector2(0, 0))
	var men := [inside]
	var c := _tick(men, rock)
	assert_eq(inside.pos, Vector2(0, 0), "a body the rock already holds inside is not ejected")
	assert_eq(c.compression[0], 0.0)


# --- the grid ----------------------------------------------------------------------------------

func test_pairs_within_finds_every_close_pair_once() -> void:
	var points := PackedVector2Array()
	for k in range(40):
		points.append(Vector2(float(k % 7) * 6.0 - 20.0, float(k / 7) * 6.0 - 20.0))
	var reach := 9.0
	var found: PackedInt32Array = SoldierPushBack.pairs_within(points, reach)
	var want: Dictionary = {}
	for a in range(points.size()):
		for b in range(a + 1, points.size()):
			if points[a].distance_to(points[b]) < reach:
				want[Vector2i(a, b)] = true
	var got: Dictionary = {}
	for k in range(0, found.size(), 2):
		var key := Vector2i(found[k], found[k + 1])
		assert_false(got.has(key), "pair %s found once" % key)
		got[key] = true
	assert_eq(got.size(), want.size(), "every close pair is found")
	for key in want:
		assert_true(got.has(key), "pair %s" % key)
