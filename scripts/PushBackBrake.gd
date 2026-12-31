class_name PushBackBrake
extends RefCounted
## SoldierPushBack's braking: a man pulls up short of the comrade in his way.

const Crowd = preload("res://scripts/PushBackCrowd.gd")
const Grid = preload("res://scripts/PushBackGrid.gd")


## Each man of `c` who stops short brakes for the first comrade in his way, as he reads him at his
## speed (_look_ahead): he can shed no more than his brake (Crowd.brake) of his speed toward that
## comrade in a tick, so he holds that speed to what he can still shed in the room between their
## bodies, and a man coming on faster than that brakes as hard as he can. A man already too fast to
## pull up in that room, even braking hard from this tick (a body cut across his path inside his
## stopping distance), cannot stop short of that comrade: he runs into him, and the bodies are held
## apart as for a shove (_part), the blow pressing on both. He reads the comrade where he stood and
## at the speed he was going as the tick began (Crowd.seen), as he saw him on the last tick, never
## at the step the comrade takes or the braking he does this tick. `grid` and `longest` are as for
## _look_ahead.
## Notes in `ahead` and `beside` (as long as the crowd) the comrade each man found in his way and
## beside it (_look_ahead), or -1. Returns for each man the comrade he runs into, or -1.
## The part of his speed that goes the way he leans on that comrade (PushBackLean) he keeps: he
## brakes as the rest of it alone would carry him.
static func _brake_for(c: Crowd, delta: float, grid: Grid, longest: float,
		ahead: PackedInt32Array, beside: PackedInt32Array) -> PackedInt32Array:
	var rush := PackedInt32Array()
	rush.resize(c.pos.size())
	rush.fill(-1)
	PushBackAhead._look_ahead(c, delta, grid, longest, ahead, beside)
	for m in range(c.pos.size()):
		var o: int = ahead[m]
		if o < 0:
			continue
		var lean: Vector2 = PushBackLean.part(c.vel[m], PushBackLean.way(c, m, o))
		c.vel[m] -= lean
		if c.vel[m] != Vector2.ZERO and _brake(c, delta, m, o):
			rush[m] = o
		c.vel[m] += lean
	return rush


## _brake_for's braking of man `m` of `c` for comrade `o` in his way, at his speed as it stands.
## Returns whether he runs into him.
static func _brake(c: Crowd, delta: float, m: int, o: int) -> bool:
	var apart: Vector2 = c.start[m] - c.start[o]
	var d: float = apart.length()
	if d <= SoldierPushBack.COINCIDENT:
		return false
	var t: float = PushBackTouch.touch(c, m, o)
	var n: Vector2 = apart / d   # from o toward m
	var room: float = maxf(0.0, d - t)
	var meet: float = _brake_meet(c, m, o)
	if meet >= 0.0:
		room = meet
		n = (apart + c.vel[m].normalized() * room) / t
	var speed: float = -c.vel[m].dot(n) - maxf(0.0, -c.seen[o].dot(n))   # his speed at o
	if speed <= 0.0:
		return false
	# The most speed he sheds this tick: what his own drive put on this tick, which he takes
	# back (it is no more than his brake), and his brake.
	var shed: float = 2.0 * c.brake[m] * delta
	if speed - shed > _pull_up(c.brake[m], delta, room):
		return true
	# He brakes now for the room he will have left after this tick's step.
	var after: float = maxf(0.0, room - speed * delta)
	var slow: float = clampf(speed - _pull_up(c.brake[m], delta, after), 0.0, shed)
	# Braking sheds his speed along his own line of travel, never turns him aside. It never
	# slows him below the pace the comrade himself goes at along that line: at that pace he no
	# longer gains on him, and what is left across it he gives up at the man's body (_stop). So
	# a man drifting onto the shoulder of one marching abreast of him marches on.
	var v_len: float = c.vel[m].length()
	var into: float = -c.vel[m].dot(n) / v_len
	var gains: float = v_len - maxf(0.0, c.seen[o].dot(c.vel[m] / v_len))
	if slow > 0.0 and into > 0.0 and gains > 0.0:
		var off: Vector2 = c.vel[m] / v_len * minf(slow / into, gains)
		c.vel[m] -= off
		c.pos[m] -= off * delta
	return false


## The most speed a man braking at `brake` can pull up from within `room`, braking a tick (`delta`)
## at a time: the v whose ticks of braking, v - brake delta, v - 2 brake delta, ..., cover the room.
static func _pull_up(brake: float, delta: float, room: float) -> float:
	var half: float = 0.5 * brake * delta
	return half + sqrt(half * half + 2.0 * brake * room)


## How far man `m` of `c`, going on along his heading (his velocity), goes before his body first
## meets comrade `o`'s, for _brake_for to brake for his speed into `o` there; -1 when he brakes for
## `o` as the two stand. The rest of his speed carries him along o's body, as a man who stops
## short slides along him (_stop), so a man whose way only grazes o's body (passing a man who
## stands a body's width off his line) need shed little or none of it, and a man coming square at
## him all of it. Not when they touch already, when his way clears o's body, or when o comes on
## toward him along his heading: then they are meeting, and he brakes for o as he stands.
static func _brake_meet(c: Crowd, m: int, o: int) -> float:
	var apart: Vector2 = c.start[m] - c.start[o]
	var t: float = PushBackTouch.touch(c, m, o)
	var u: Vector2 = c.vel[m].normalized()
	var across: float = absf(apart.cross(u))
	if apart.length() <= t or across >= t or c.seen[o].dot(u) < 0.0:
		return -1.0
	return maxf(0.0, -apart.dot(u) - sqrt(t * t - across * across))
