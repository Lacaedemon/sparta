class_name PushBackGiveWay
extends RefCounted
## SoldierPushBack's rule of the road between two comrades in each other's way.
## native/src/ copies this in C++ (native/README.md): change both together.

const Crowd = preload("res://scripts/PushBackCrowd.gd")
const Grid = preload("res://scripts/PushBackGrid.gd")


## The rule of the road for each man of `c` who stops short of others (none running from the enemy,
## nor riding a runner down). A man under his own steering never walks into a comrade, so any
## passing happens before they touch. Each man decides for himself, from his own step (`want`) and
## from what he saw of the comrade on the last tick: where he stood and how he was going as the
## tick began (Crowd.seen). Here no man reads the comrade's sidestep of this tick, and no choice
## hangs on the order the meets are taken in. But his inputs carry reads of this tick:
## - whether the comrade stops short (Crowd.stops, below), as the comrade's own steering left it;
## - the comrade's way to his place (Crowd.place), as that steering left it, where it says whether
##   the comrade heads for him or stands on his place (PushBackYield._heads,
##   PushBackDoubt._on_place), which of them is the farther from his place (PushBackYield._yields),
##   whether one keeps behind the other in a file (_keeps_behind), whether the comrade's place is
##   under a man of another unit (PushBackFollow._place_taken), and which side the comrade would
##   step aside to (PushBackSidestep._way);
## - `cut`, whether he stopped short of the comrade (PushBackStopShort._stop), which reads the
##   comrade's step of this tick (PushBackTouch._stood, _stop_normal and _excess read where it
##   ends, Crowd.step) and whom the comrade dresses on (Crowd.dresses);
## - where he stands (Crowd.pos), which the passes before this one move on reads of the comrade
##   from this tick, among them the slide along him (_stop), the brake for the man ahead
##   (PushBackBrake), the meeting (PushBackLanes._up_to), the wedge, which shortens or holds his step
##   (PushBackWedge._halt_wedged), and keeping beside him (PushBackBeside._keep_beside, which reads
##   his step and his place). Whether he gets on (PushBackYield._gets_on) reads that position;
## - `ahead`, the comrade he found in his way (PushBackAhead._look_ahead), which reads whom that
##   comrade dresses on this tick (Crowd.dresses, set by SoldierBodies.step).
## A man is in a comrade's way when he stopped short of him (`cut`) and gets nowhere on his own
## step (PushBackYield._gets_on), when he walks into the hollow between him and another standing man
## of his unit (PushBackAlongRow.in_hollow), or when the two come down each other's lane (_in_lane). Read
## among the pairs and each man with the comrade he found in his way (`ahead`, _look_ahead).
## Then the man who must go round is a walker (PushBackYield._yields): of a man heading for the
## other (his own step has some part toward him) and one not, the one heading for him steps aside,
## and a man standing at his place (no step of his own, or within a step of it,
## PushBackDoubt._on_place) heads for nobody and holds. When both head for each other, the one
## farther from his own place steps aside; when the comrade is the farther but has no room to step
## aside on either side (PushBackSidestep._sidestep, read off where the men stood), the man goes
## round him instead. Two men as far from their places both step aside, each to the side his way
## takes him (keep right, when square). Stepping aside is read afresh each tick, so he keeps
## stepping aside until he is out of the other's lane; PushBackBeside._keep_beside then stops him
## closing back in until they are past, and he goes on. He steps aside once a tick, for the nearest
## comrade he goes round, as they stood when the tick began; of two as near, the step the more to
## his right along his way, then the more along it.
## One exception to going round: a walker stopped short of a man of his own file who stands between
## him and his place waits on him (_keeps_behind), and that man does not step aside for him either,
## so the file keeps its order. And a man whose own place lies under the body of a man of another
## unit (PushBackFollow._place_taken) has no side to go round to: a side read afresh each tick off
## where the two stand turns him back and forth. He is in doubt, so he does not step aside but
## follows his leader (PushBackFollow._follow), at this meet or any other; the man he meets, if
## heading for him, goes round him as round a man with no room on either side. Returns, per man, 1
## for each man in doubt so.
static func _give_way(c: Crowd, pairs: PackedInt32Array, cut: PackedByteArray,
		want: PackedVector2Array, delta: float, grid: Grid, look: float,
		ahead: PackedInt32Array) -> PackedByteArray:
	var n: int = c.pos.size()
	var doubt := PackedByteArray()   # the men whose place lies under a man of another unit
	doubt.resize(n)
	var saw := PackedVector2Array()   # each man's step as his comrades saw him going last tick
	saw.resize(n)
	for m in range(n):
		saw[m] = c.seen[m] * delta
	var meets := pairs.duplicate()   # the pairs, then each man and the comrade in his way
	for m in range(n):
		if ahead[m] >= 0:
			meets.append(m)
			meets.append(ahead[m])
	var step := PackedVector2Array()   # the sidestep each man picked, from where he began the tick
	step.resize(n)
	var nearest := PackedFloat64Array()   # how far off the comrade he picked it for stood, squared
	nearest.resize(n)
	nearest.fill(INF)
	var met: int = pairs.size()
	for k in range(0, meets.size(), 2):
		var i: int = meets[k]
		var j: int = meets[k + 1]
		if c.team[i] != c.team[j] or c.down[i] == 1 or c.down[j] == 1 \
				or c.stops[i] == 0 or c.stops[j] == 0:
			continue
		for side in range(2):
			var m: int = i if side == 0 else j
			var o: int = j if side == 0 else i
			var stuck: bool = (k < met and cut[k + side] == 1 and not PushBackYield._gets_on(c, m,
					want)) or PushBackAlongRow.in_hollow(c, grid, look, m, o, want, delta)
			if not stuck and not PushBackLanes._in_lane(c, m, o, want, saw):
				continue
			var s: Vector2 = PushBackGoRound._round(c, grid, look, m, o, want, saw, delta, doubt)
			var d: float = c.start[m].distance_squared_to(c.start[o])
			if s != Vector2.ZERO and PushBackGoRound._rather(c, m, want, d, s, nearest[m], step[m]):
				nearest[m] = d
				step[m] = s
	for m in range(n):
		if step[m] != Vector2.ZERO and doubt[m] == 0:
			c.pos[m] = c.start[m] + step[m]
			c.vel[m] = Vector2.ZERO
	return doubt
