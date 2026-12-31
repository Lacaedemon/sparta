extends RefCounted
## A crowd for the press tests: men as test_soldier_push_back's harness steps them, one tick at a
## time through PushBackSettle.
## Not a GUT test (no test_ prefix), so the runner never collects it; preload it as a const.

const DELTA := 1.0 / 60.0
const R := 4.5            # a foot soldier's body radius, wu
const TOUCH := 2.0 * R
const ACCEL := 30.0       # a foot soldier's body acceleration, wu/s^2
const PACE := 45.0        # a foot soldier's walking speed, wu/s


## A man of the crowd: where he stands, the velocity he drives at, and whether he stops short.
class Man:
	var pos: Vector2
	var vel: Vector2 = Vector2.ZERO
	var drive: Vector2 = Vector2.ZERO
	var stops: bool = true
	var team: int = 0
	var pressed: bool = false   # whether he was held fast last tick (Crowd.in_press)
	var held := PackedInt32Array()   # the men he felt held fast against him last tick (Crowd.held_last)
	var ways := PackedVector2Array()   # the way he felt each held (Crowd.held_last_way)
	var file: int = -1   # the file of his place (Crowd.file): -1, none dealt
	var place: Vector2 = Vector2.INF   # where his place is (Crowd.place reads his way to it): INF, none

	func _init(p: Vector2, d: Vector2 = Vector2.ZERO, s: bool = true) -> void:
		pos = p
		drive = d
		stops = s


## One tick for `men`, as test_soldier_push_back's harness steps them; returns the crowd resolved.
## Each man's own step is held off the rock before he is gathered, as the body step holds it
## (BodyStep.held_off, Crowd.held_off), and each remembers whom he felt held fast against him last
## tick (Crowd.held_last).
static func tick(men: Array, rocks: Array[Rect2] = [], ground: Rect2 = Rect2()) -> SoldierPushBack.Crowd:
	var c := SoldierPushBack.Crowd.new()
	var grown: Array[Rect2] = []
	for r in rocks:
		grown.append(r.grow(R))
	c.add_group(TOUCH, grown, ground)
	c.add_group(TOUCH, grown, ground)
	for m: Man in men:
		var v: Vector2 = m.vel.move_toward(m.drive, ACCEL * DELTA)
		var held: bool = not rocks.is_empty() and not PathField.inside_any_rect(m.pos, rocks)
		var to: Vector2 = m.pos + v * DELTA
		var off: Vector2 = PathField.push_out_of_rects(to, grown, SoldierPushBack.ROCK_PASSES, Rect2()) \
				if held else to
		var way: Vector2 = m.place - m.pos if m.place.is_finite() else Vector2.ZERO
		var k: int = c.add(m.pos, off, v, 1.0, R, ACCEL, m.team, m.team, m.stops, held, false, PACE,
				way, ACCEL, m.file, false, 0.0, m.pressed)
		c.held_off[k] = to - off
		c.held_last[k] = m.held
		c.held_last_way[k] = m.ways
	PushBackSettle.settle(c, DELTA)
	for k in range(men.size()):
		men[k].pos = c.pos[k]
		men[k].vel = c.vel[k]
		men[k].pressed = not c.held_fast.is_empty() and c.held_fast[k] == 1
		men[k].held = PackedInt32Array()
		men[k].ways = PackedVector2Array()
	for q in range(0, c.held_by.size(), 2):
		var m: Man = men[c.held_by[q]]
		if not m.held.has(c.held_by[q + 1]):
			var held: PackedInt32Array = m.held
			var ways: PackedVector2Array = m.ways
			held.append(c.held_by[q + 1])
			ways.append(c.held_way[q >> 1])
			m.held = held
			m.ways = ways
	return c


## A file of `pushers` men of `team` driving at `drive`, the nearest one body from `front`.
static func file(pushers: int, front: Vector2, drive: Vector2, team: int = 0) -> Array:
	var men := []
	var back: Vector2 = -drive.normalized() * TOUCH
	for k in range(pushers):
		var m := Man.new(front + back * float(pushers - k), drive, false)
		m.team = team
		men.append(m)
	return men


## A file of k men driven into a man against rock presses him with k men's push (mass * accel each),
## and the rock holds him with that less his own: 2 k - 1 men's push in all.
static func pinned_compression(k: int) -> float:
	return (2.0 * k - 1.0) * ACCEL
