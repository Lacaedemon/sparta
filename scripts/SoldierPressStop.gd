class_name SoldierPressStop
extends RefCounted
## Men stopping down a press (PushBackSettle.settle). A man is held fast by the rock he stands on
## (PushBackHold.rock_way) or a foe touching him, and after the solver's passes by the edge
## of his ground where it held him off it (PushBackHold._fence); a man whose own step bears on a
## man held fast is held fast in turn. A man touching a man held fast keeps no speed into him
## beyond what that man goes away at, so a file in a press carries only what its legs push this
## tick all the way back. A man touching only free comrades meets them once
## (PushBackComrades._go_together) and brakes on his legs, so a file stepping out of a press keeps
## its file. Being held fast is no man's choice: it is the contact constraint that a body cannot
## move into one that cannot move, carried pair by touching pair over the passes as _part carries
## an overlap, each pair reading only its two men. No man's legs read it this tick: each feels his
## own next tick (Crowd.held_fast, in_press).

## Passes of men stopping down a press per tick, each way (alternating, _spread): a solver
## convergence count. A pass carries a stop at least one man, a whole straight file in order, so
## 2 * 16 cover a press 32 deep, more than the Thebans' 25 shields at Delium (Thucydides 4.93).
## They end at a pass that stops and holds nobody new (every trim counts, float32 leftovers too).
const STOP_PASSES: int = 16


## Stop the men of `c` down every press over the pairs `touching` of `pairs` (each pair whose two
## men touch, PushBackTouch.touching, and no other), but not two men a runner's blow fell on
## (`blow[q]`) nor two foes who met (`met[q]`) against each other while each goes as the passes
## left him; once the stop changes one, the other stops on him. Who ends held goes to
## c.held_fast, for each man to feel next tick. Returns looks.
static func settle(c: SoldierPushBack.Crowd, pairs: PackedInt32Array, touching: PackedInt32Array,
		blow: PackedByteArray, met: PackedByteArray) -> int:
	c.held_fast = _held(c, pairs, touching)
	return _spread(c, pairs, touching, c.held_fast, blow, met, c.vel.duplicate())


## Spread `held` down the presses of `c` over `touching` (passes alternate direction,
## STOP_PASSES), but not in a pair settle spares (`blow`, `met`, `at`).
static func _spread(c: SoldierPushBack.Crowd, pairs: PackedInt32Array, touching: PackedInt32Array,
		held: PackedByteArray, blow: PackedByteArray, met: PackedByteArray,
		at: PackedVector2Array) -> int:
	if held.find(1) < 0:
		return 0
	var looks: int = 0
	for stop_pass in range(2 * STOP_PASSES):
		looks += touching.size()
		var changed: bool = false
		for m in range(touching.size()):
			var q: int = touching[m] if stop_pass % 2 == 0 else touching[touching.size() - 1 - m]
			var i: int = pairs[2 * q]
			var j: int = pairs[2 * q + 1]
			var stop: bool = blow[q] == 0
			stop = stop and not (met[q] == 1 and c.vel[i] == at[i] and c.vel[j] == at[j])
			changed = _against(c, held, i, j, stop) or changed
			changed = _against(c, held, j, i, stop) or changed
		if not changed:
			break
	return looks


## Man `i` of `c` against man `j`, touching him: if j is held fast, i keeps no speed into him beyond
## what j goes away at (PushBackStopInto.stop_into) when `stop`; and is held fast himself when his
## own step bears on j (a man passing alongside does not). Returns whether this trimmed or newly
## held i.
static func _against(c: SoldierPushBack.Crowd, held: PackedByteArray, i: int, j: int,
		stop: bool) -> bool:
	if held[j] == 0:
		return false
	var trimmed: bool = stop and PushBackStopInto.stop_into(c, i, j)
	if held[i] == 1 or c.down[i] == 1 or c.down[j] == 1:
		return trimmed
	var toward: Vector2 = (c.pos[j] - c.pos[i]).normalized()
	if c.step[i].dot(toward) <= PushBackRoundoff.at(c.pos[i]):
		return trimmed
	held[i] = 1
	return true


## One flag per man of `c`: whether the rock, the edge of his ground where his fence held him off it
## (PushBackHold.holds_now; merely standing on it or off his ground holds nobody up) or a foe
## touching him (among the pairs `touching` of `pairs`) holds him fast this tick.
static func _held(c: SoldierPushBack.Crowd, pairs: PackedInt32Array,
		touching: PackedInt32Array) -> PackedByteArray:
	var held := PackedByteArray()
	held.resize(c.pos.size())
	for i in range(c.pos.size()):
		if PushBackHold.holds_now(c, i) or PushBackHold.rock_way(c, i) != Vector2.ZERO:
			held[i] = 1
	for q in touching:
		var i: int = pairs[2 * q]
		var j: int = pairs[2 * q + 1]
		if c.team[i] != c.team[j]:
			held[i] = 1
			held[j] = 1
	return held
