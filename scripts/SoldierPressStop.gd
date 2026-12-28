class_name SoldierPressStop
extends RefCounted
## Men stopping down a press (PushBackSettle.settle). A man is held fast one way by what stops him
## going it: the rock that held him off it (PushBackHold.rock_holds), the edge of his ground where
## it held him off it (PushBackHold.fence_holds, each edge alone); a foe touching him holds him fast
## every way (ANY_WAY). A man touching a man held fast keeps no speed the way that man cannot go
## beyond what that man goes that way, and only when his own body bears on him that way: a man
## passing along a rock face or an edge, or pressing a man along it, goes on as he was. A man held
## every way stops each man whose body bears on him along the line between them. A man whose own
## step bears on a man held fast is held fast that same way in turn, so a file in a press carries
## only what its legs push this tick all the way back. A man touching only free comrades meets them
## once (PushBackComrades._go_together) and brakes on his legs, so a file stepping out of a press
## keeps its file. Being held fast is no man's choice: it is the contact constraint that a body cannot
## move into one that cannot move, carried pair by touching pair over the passes as _part carries
## an overlap, each pair reading only its two men. No man's legs read it this tick: each feels his
## own next tick (Crowd.held_fast, in_press).

## Passes of men stopping down a press per tick, each way (alternating, _spread): a solver
## convergence count. A pass carries a stop at least one man, a whole straight file in order, so
## 2 * 16 cover a press 32 deep, more than the Thebans' 25 shields at Delium (Thucydides 4.93).
## They end at a pass that stops and holds nobody new (every trim counts, float32 leftovers too).
const STOP_PASSES: int = 16
## The hold of a man held fast every way (by a foe touching him, _held), not one way only.
const ANY_WAY := Vector2.ZERO


## The ways the men of a crowd are held fast: each hold is one man and a unit way he cannot go,
## chained man by man (`first`, `next`).
class Holds:
	## Per man, his latest hold (-1: none).
	var first := PackedInt32Array()
	## Per hold, the man's hold before it (-1: none).
	var next := PackedInt32Array()
	## Per hold, the way he cannot go.
	var way := PackedVector2Array()

	func _init(n: int) -> void:
		first.resize(n)
		first.fill(-1)

	## Hold man `i` from going `w`, unless he is held that way already. Returns whether it is new.
	func add(i: int, w: Vector2) -> bool:
		var e: int = first[i]
		while e >= 0:
			if way[e] == w:
				return false
			e = next[e]
		next.append(first[i])
		way.append(w)
		first[i] = way.size() - 1
		return true

	## One flag per man: whether anything holds him fast.
	func flags() -> PackedByteArray:
		var out := PackedByteArray()
		out.resize(first.size())
		for i in range(first.size()):
			out[i] = 1 if first[i] >= 0 else 0
		return out


## Stop the men of `c` down every press over the pairs `touching` of `pairs` (each pair whose two
## men touch, PushBackTouch.touching, and no other), but not two men a runner's blow fell on
## (`blow[q]`) nor two foes who met (`met[q]`) against each other while each goes as the passes
## left him; once the stop changes one, the other stops on him. Who ends held goes to
## c.held_fast, for each man to feel next tick. Returns looks.
static func settle(c: SoldierPushBack.Crowd, pairs: PackedInt32Array, touching: PackedInt32Array,
		blow: PackedByteArray, met: PackedByteArray) -> int:
	var holds: Holds = _held(c, pairs, touching)
	var looks: int = _spread(c, pairs, touching, holds, blow, met, c.vel.duplicate())
	c.held_fast = holds.flags()
	return looks


## Spread `holds` down the presses of `c` over `touching` (passes alternate direction,
## STOP_PASSES), but not in a pair settle spares (`blow`, `met`, `at`).
static func _spread(c: SoldierPushBack.Crowd, pairs: PackedInt32Array, touching: PackedInt32Array,
		holds: Holds, blow: PackedByteArray, met: PackedByteArray,
		at: PackedVector2Array) -> int:
	if holds.way.is_empty():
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
			changed = _against(c, holds, i, j, stop) or changed
			changed = _against(c, holds, j, i, stop) or changed
		if not changed:
			break
	return looks


## Man `i` of `c` against man `j`, touching him, for each way `w` that j is held (`holds`) and that
## i's body bears on him (the line from i to j leans along w): i keeps no speed along w beyond what
## j goes along it (PushBackStopInto.stop_into) when `stop`, and is held that way himself when his
## own step goes along w (a man passing alongside does not). Held every way (ANY_WAY), j is held
## along the line from i to j, and i in turn every way. Returns whether this trimmed or newly held
## i.
static func _against(c: SoldierPushBack.Crowd, holds: Holds, i: int, j: int, stop: bool) -> bool:
	var e: int = holds.first[j]
	if e < 0 or c.down[i] == 1 or c.down[j] == 1:
		return false
	var toward: Vector2 = c.pos[j] - c.pos[i]
	var changed: bool = false
	while e >= 0:
		var w: Vector2 = holds.way[e]
		e = holds.next[e]
		var held: Vector2 = w
		if w == ANY_WAY:
			w = toward.normalized()   # held every way: the way i's body bears on him
		if toward.dot(w) <= 0.0:
			continue   # his body does not bear on j the way j is held
		changed = (stop and PushBackStopInto.stop_into(c, i, j, w)) or changed
		if c.step[i].dot(w) > PushBackRoundoff.at(c.pos[i]):
			changed = holds.add(i, held) or changed
	return changed


## Each man of `c` held fast this tick, and each way: by the rock that held him off it, by each edge
## of his ground that held him off it (PushBackHold; merely standing on either, or off his ground,
## holds nobody up), and every way (ANY_WAY) by each foe touching him (among the pairs `touching`
## of `pairs`). Held only along the line to his foe, a man pinned between his own file and ten foes
## died in 357 s instead of the cited 263 +/- 13 s under crush damage (a later branch), because
## his file matched his standing speed and so never pressed him.
## TODO(#2385): a foe can give way, so he should not hold a man fast against pushes from every
## side, nor should that hold carry down the file behind him (_against) as it does.
static func _held(c: SoldierPushBack.Crowd, pairs: PackedInt32Array,
		touching: PackedInt32Array) -> Holds:
	var holds := Holds.new(c.pos.size())
	for i in range(c.pos.size()):
		var rock: Vector2 = PushBackHold.rock_holds(c, i)
		if rock != Vector2.ZERO:
			holds.add(i, rock)
		var fence: Vector2 = PushBackHold.fence_holds(c, i)
		if fence.x != 0.0:
			holds.add(i, Vector2(fence.x, 0.0))
		if fence.y != 0.0:
			holds.add(i, Vector2(0.0, fence.y))
	for q in touching:
		var i: int = pairs[2 * q]
		var j: int = pairs[2 * q + 1]
		if c.team[i] != c.team[j]:
			holds.add(i, ANY_WAY)
			holds.add(j, ANY_WAY)
	return holds
