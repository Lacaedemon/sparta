class_name SoldierPressStop
extends RefCounted
## Men stopping down a press (PushBackSettle.settle). A man is held fast one way by what stops him
## going it: the rock that held him off it (PushBackHold.rock_holds), the edge of his ground where
## it held him off it (PushBackHold.fence_holds, each edge alone), the trunk or boulder that held
## him off it, into it (PushBackHold.trunk_holds); a foe touching him holds him fast
## every way (PressHolds.ANY_WAY). A man touching a man held fast keeps no speed the way that man
## cannot go beyond what that man goes that way, and none that way when that man comes back against
## it; and only when his own body bears on him that way: a man passing along a rock face or an edge,
## or pressing a man along it, goes on as he was. A man held every way stops each man whose body
## bears on him along the line between them. A man whose own step bears on a man held fast is held
## fast that same way in turn, so a file in a press carries only what its legs push this tick all
## the way back. A man touching only free comrades meets them once (PushBackComrades._go_together)
## and brakes on his legs, so a file stepping out of a press keeps its file. Being held fast is no
## man's choice: it is the contact constraint that a body cannot move into one that cannot move,
## carried pair by touching pair over the passes as _part carries an overlap, each pair reading
## only its two men. No man's legs read it this tick: each feels his own next tick
## (Crowd.held_fast, in_press).

## Passes of men stopping down a press per tick, each way (alternating, _spread): a solver
## convergence count. A pass carries a stop at least one man, a whole straight file in order, so
## 2 * 16 cover a press 32 deep, more than the Thebans' 25 shields at Delium (Thucydides 4.93).
## They end at a pass that stops and holds nobody new (every trim counts, float32 leftovers too).
const STOP_PASSES: int = 16


## Stop the men of `c` down every press over the pairs `touching` of `pairs` (each pair whose two
## men touch, PushBackTouch.touching, and no other), but not two men a runner's blow fell on
## (`blow[q]`) nor two foes who met (`met[q]`) against each other while each goes as the passes
## left him; once the stop changes one, the other stops on him. Who ends held (PressHolds.of) goes
## to c.held_fast, for each man to feel next tick, and who bore on a comrade held fast to
## c.held_by (_note_held). Returns looks.
static func settle(c: SoldierPushBack.Crowd, pairs: PackedInt32Array, touching: PackedInt32Array,
		blow: PackedByteArray, met: PackedByteArray) -> int:
	var holds := PressHolds.of(c, pairs, touching)
	var looks: int = _spread(c, pairs, touching, holds, blow, met, c.vel.duplicate())
	c.held_fast = holds.flags()
	_note_held(c, pairs, touching, holds)
	return looks


## Note in `c` (Crowd.held_by, held_way) each man of the pairs `touching` of `pairs` whose body
## bears on a comrade held from in front, and the way that comrade is held: the way `holds` has
## him held, or the way the rock or a trunk held his own step back off it before he was gathered
## (Crowd.held_off), each by more than the roundoff of where he stands. He felt a comrade who did
## not give way to him that way, and leans on him that way next tick (PushBackLean). Read off each
## touching pair alone, as _against reads it.
static func _note_held(c: SoldierPushBack.Crowd, pairs: PackedInt32Array,
		touching: PackedInt32Array, holds: PressHolds) -> void:
	for q in touching:
		for side in range(2):
			var i: int = pairs[2 * q + side]
			var j: int = pairs[2 * q + 1 - side]
			if c.group[i] != c.group[j] or c.down[i] == 1 or c.down[j] == 1:
				continue
			var way: Vector2 = _held_toward(c, holds, j, c.pos[j] - c.pos[i])
			if way != Vector2.ZERO:
				c.held_by.append(i)
				c.held_by.append(j)
				c.held_way.append(way)


## The unit way man `j` of `c` is held that the line `toward` him (any length) bears on most: a way
## `holds` has him held (every way: along `toward`), or the way his own step was held back off the
## rock or a trunk (_note_held), where `toward` bears on it by more than the roundoff of where he
## stands. Vector2.ZERO when none.
static func _held_toward(c: SoldierPushBack.Crowd, holds: PressHolds, j: int,
		toward: Vector2) -> Vector2:
	var d: float = toward.length()
	if d <= SoldierPushBack.COINCIDENT:
		return Vector2.ZERO
	var roundoff: float = PushBackRoundoff.at(c.pos[j])
	var best := Vector2.ZERO
	var most: float = 0.0
	var ways: Array[Vector2] = [c.held_off[j].normalized()]
	if c.held_off[j].dot(toward / d) <= roundoff:
		ways.clear()
	var e: int = holds.first[j]
	while e >= 0:
		ways.append(toward / d if holds.way[e] == PressHolds.ANY_WAY else holds.way[e])
		e = holds.next[e]
	for w in ways:
		var bears: float = toward.dot(w)
		if bears > roundoff and bears > most:
			best = w
			most = bears
	return best


## Spread `holds` down the presses of `c` over `touching` (passes alternate direction,
## STOP_PASSES), but not in a pair settle spares (`blow`, `met`, `at`).
static func _spread(c: SoldierPushBack.Crowd, pairs: PackedInt32Array, touching: PackedInt32Array,
		holds: PressHolds, blow: PackedByteArray, met: PackedByteArray,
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
## j goes along it, and none when j comes back against it (PushBackStopInto.stop_into), when
## `stop`, and is held that way himself when his own step goes along w (a man passing alongside
## does not). Held every way (PressHolds.ANY_WAY), j is held along the line from i to j, and i in
## turn every way. Returns whether this trimmed or newly held i.
static func _against(c: SoldierPushBack.Crowd, holds: PressHolds, i: int, j: int,
		stop: bool) -> bool:
	var e: int = holds.first[j]
	if e < 0 or c.down[i] == 1 or c.down[j] == 1:
		return false
	var toward: Vector2 = c.pos[j] - c.pos[i]
	var changed: bool = false
	while e >= 0:
		var w: Vector2 = holds.way[e]
		e = holds.next[e]
		var held: Vector2 = w
		if w == PressHolds.ANY_WAY:
			w = toward.normalized()   # held every way: the way i's body bears on him
		if toward.dot(w) <= 0.0:
			continue   # his body does not bear on j the way j is held
		changed = (stop and PushBackStopInto.stop_into(c, i, j, w)) or changed
		if c.step[i].dot(w) > PushBackRoundoff.at(c.pos[i]):
			changed = holds.add(i, held) or changed
	return changed
