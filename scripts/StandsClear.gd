class_name StandsClear
## A man coming in to his place finds a comrade standing on it who has yet to go on to his own. Most
## often a push gets both of them in, so he presses in first. But he may shut the way the comrade must
## take, and at locked shields, where the men fill the ground, neither then ever gets in. So once he
## has pressed for a while he stands clear of the place, a body off it, to let the comrade go on; and
## if the comrade has not gone after a longer while, he presses in again, and so on by turns. Each man
## reads it for himself, from where he and the comrades about his place stood last tick. No source we
## hold says what men do here, or for how long: it is the sim's reading, and the two times were
## measured to serve blocks of many shapes.

const WorldScaleRef = preload("res://scripts/WorldScale.gd")

## A comrade slower than this is held up; a quicker one is walking on, and is soon gone (a quarter
## of a metre a second).
const HELD_UP_SPEED: float = 0.25 * WorldScaleRef.WU_PER_M
## How long, in seconds, a man presses in to a taken place before he stands clear of it.
const PRESS_FOR: float = 1.5
## How long, in seconds, he then stands clear before he presses in again.
const STAND_FOR: float = 6.0


## Where each man of `unit` heads for on his way to his place of `places`, as headings has it, once
## the time each has found his place taken (Unit._sim_shut_out) has run on by `delta`.
static func step(unit: Unit, places: PackedVector2Array, touch: float, on_place: float,
		delta: float) -> PackedVector2Array:
	var n: int = places.size()
	if unit._sim_shut_out.size() != n:
		unit._sim_shut_out.resize(n)   # a man new to it has yet to find his place taken
	var shut_out: PackedByteArray = shut_out_of(unit._sim_soldier_pos, places, touch, on_place,
			unit._sim_felt, unit._sim_body_vel)
	for i in range(n):
		if shut_out[i] == 1:
			unit._sim_shut_out[i] += delta
	return headings(unit._sim_soldier_pos, places, touch, shut_out, unit._sim_shut_out)


## 1 for each of the men at `here` who finds his place of `places` taken. He is less than a body
## (`touch`) from it, and so is a comrade who is off his own (farther than `on_place` from it), and he
## felt that comrade against him (`felt`, Unit._sim_felt) or the comrade is held up (his speed of `vel`
## no more than `held_up`). Not a comrade whose place he himself stands on: those two may change
## places (NeighboursTrade).
static func shut_out_of(here: PackedVector2Array, places: PackedVector2Array, touch: float,
		on_place: float, felt: Array, vel: PackedVector2Array,
		held_up: float = HELD_UP_SPEED) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(here.size())
	var off := OffTheirPlaces.new(here, places, on_place, touch)   # only they wait, or are waited for
	for i in off.men:
		if here[i].distance_squared_to(places[i]) >= touch * touch:
			continue
		var mine: PackedInt32Array = felt[i] if i < felt.size() else PackedInt32Array()
		for j in off.about(places[i], touch):
			if j != i and here[i].distance_squared_to(places[j]) >= touch * touch \
					and (vel[j].length_squared() <= held_up * held_up or mine.has(j)):
				out[i] = 1
				break
	return out


## Where each of the men at `here` heads for: his place of `places`, or while he stands clear of it,
## the spot a body (`touch`) off it, straight back from it to where he stands. A man shut out of his
## place (`shut_out`) presses in for `press_for` seconds and then stands clear for `stand_for`, by
## turns, going by how long he has been shut out so far (`seconds`).
static func headings(here: PackedVector2Array, places: PackedVector2Array, touch: float,
		shut_out: PackedByteArray, seconds: PackedFloat32Array, press_for: float = PRESS_FOR,
		stand_for: float = STAND_FOR) -> PackedVector2Array:
	var out: PackedVector2Array = places.duplicate()
	for i in range(here.size()):
		if shut_out[i] == 1 and fmod(seconds[i], press_for + stand_for) >= press_for:
			out[i] = places[i] + (here[i] - places[i]).normalized() * touch
	return out
