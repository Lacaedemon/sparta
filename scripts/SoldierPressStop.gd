class_name SoldierPressStop
extends RefCounted
## Men stopping down a press (SoldierPushBack.settle). A man is held fast by the rock he stands on
## (SoldierSqueezeLinks.rock_way), by the edge of his ground he stands on, or by a foe touching
## him; and a man whose own step bears on a man held fast is held fast in turn. A man touching a
## man held fast keeps no speed into him beyond what that man goes away at, so a file in a press
## carries only what its legs push this tick all the way back. A man touching only free comrades
## is stopped against them once (settle's own pass) and brakes on his legs from there, so a file
## stepping out of a press keeps its file as it steps. Bottom-up: each man reads only the men he
## touches.

## How near (wu) the edge of his ground a man stands on it: well above a position's roundoff.
const ON_EDGE: float = 1e-3


## Stop the men of `c` down every press, over `pairs` (settle's pairs; `near` the indices of the
## touching ones). Returns the walks over `near` it took.
static func settle(c: SoldierPushBack.Crowd, pairs: PackedInt32Array, near: PackedInt32Array) -> int:
	return _spread(c, pairs, near, _held(c, pairs, near), true)


## Mark in `c.in_press` the men of `c` in a press as the tick's contact begins, over `pairs`
## (settle's pairs). A man stepping away from a man pressing him goes with the press only in one
## (SoldierPushBack._part); out of one, he keeps his file on his legs. Returns the walks it took.
static func mark(c: SoldierPushBack.Crowd, pairs: PackedInt32Array) -> int:
	var near := PackedInt32Array()
	for q in range(pairs.size() / 2):
		if _touching(c, pairs[2 * q], pairs[2 * q + 1]):
			near.append(q)
	c.in_press = _held(c, pairs, near)
	return 1 + _spread(c, pairs, near, c.in_press, false)


## Spread `held` down the presses of `c` over the touching pairs `near`, stopping each man against
## the man held fast he touches when `stop`. Passes alternate direction, so a straight file settles
## in two whichever way the grid walk found its pairs (SoldierPushBack.STOP_PASSES). Returns the
## walks over `near` it took.
static func _spread(c: SoldierPushBack.Crowd, pairs: PackedInt32Array, near: PackedInt32Array,
		held: PackedByteArray, stop: bool) -> int:
	if held.find(1) < 0:
		return 0
	var walks: int = 0
	for stop_pass in range(2 * SoldierPushBack.STOP_PASSES):
		walks += 1
		var changed: bool = false
		for m in range(near.size()):
			var q: int = near[m] if stop_pass % 2 == 0 else near[near.size() - 1 - m]
			changed = _against(c, held, pairs[2 * q], pairs[2 * q + 1], stop) or changed
			changed = _against(c, held, pairs[2 * q + 1], pairs[2 * q], stop) or changed
		if not changed:
			break
	return walks


## Man `i` of `c` against man `j`: if j is held fast, i keeps no speed into him beyond what j goes
## away at (SoldierPushBack.stop_into) when `stop`, and is held fast himself when his own step
## bears on j (a man passing alongside does not). Returns whether this trimmed or newly held i.
static func _against(c: SoldierPushBack.Crowd, held: PackedByteArray, i: int, j: int,
		stop: bool) -> bool:
	if held[j] == 0:
		return false
	var trimmed: bool = stop and SoldierPushBack.stop_into(c, i, j)
	if held[i] == 1 or c.down[i] == 1 or c.down[j] == 1 or not _touching(c, i, j):
		return trimmed
	var toward: Vector2 = (c.pos[j] - c.pos[i]).normalized()
	if c.step[i].dot(toward) <= SoldierPushBack.ROUNDOFF * maxf(1.0, c.pos[i].length()):
		return trimmed
	held[i] = 1
	return true


## Whether men `i` and `j` of `c` touch, apart.
static func _touching(c: SoldierPushBack.Crowd, i: int, j: int) -> bool:
	var d: float = c.pos[i].distance_to(c.pos[j])
	return d > SoldierPushBack.COINCIDENT and d <= SoldierPushBack.touch(c, i, j) * (1.0 + 1e-4)


## One flag per man of `c`: whether the rock, the edge of his ground or a foe touching him (over
## the touching pairs `near` of `pairs`) holds him fast this tick.
static func _held(c: SoldierPushBack.Crowd, pairs: PackedInt32Array,
		near: PackedInt32Array) -> PackedByteArray:
	var held := PackedByteArray()
	held.resize(c.pos.size())
	for i in range(c.pos.size()):
		var g: int = c.group[i]
		var ground: Rect2 = c.group_ground[g] if g < c.group_ground.size() else Rect2()
		if SoldierSqueezeLinks.rock_way(c, i) != Vector2.ZERO \
				or (ground.has_area() and not ground.grow(-ON_EDGE).has_point(c.pos[i])):
			held[i] = 1
	for q in near:
		if c.team[pairs[2 * q]] != c.team[pairs[2 * q + 1]]:
			held[pairs[2 * q]] = 1
			held[pairs[2 * q + 1]] = 1
	return held
