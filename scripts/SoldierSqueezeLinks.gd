class_name SoldierSqueezeLinks
extends RefCounted
## The links SoldierSqueeze passes force across, read from a crowd once contact is done, and what
## each man drives with.
##
## A man drives into a body touching him when contact took away part of his own step this tick
## toward it (beyond the roundoff of a position): his step less where he ended up, along the way
## to it. He drives with the force taking that much of his step away took: his mass times that
## much, over delta squared. So a graze takes little and drives with little, and a man going away
## as fast as he is followed takes nothing. Men stop against each other down the whole
## press (SoldierPushBack._stop_closing), so a file standing in a press steps each tick only as
## far as its legs carry it in a tick (accel * delta^2): each man of it drives with mass * accel,
## his strength, and a blow struck head-on at speed with what stopping that speed takes. A man
## also drives as far as his step goes into the rock. He drives with the largest of these, and
## links to each body he drives into, in the share his step went into it. A man not driving links
## to the men he pressed (Crowd.presses), so what is shoved through him passes on. A felled man is
## in no body link.

## How near (wu) the margin of the rock a man stands on it: well above a position's roundoff.
const ON_ROCK: float = 1e-3


## [drive, src, dst, wgt] for crowd `c`: what each man drives with, and each link's man, the man
## he passes to, and its share. `pairs` and `touching` are settle's pairs and which touch.
static func build(c: SoldierPushBack.Crowd, pairs: PackedInt32Array, touching: PackedByteArray,
		delta: float) -> Array:
	var n: int = c.pos.size()
	var drive := PackedFloat32Array()
	drive.resize(n)
	var src := PackedInt32Array()
	var dst := PackedInt32Array()
	var wgt := PackedFloat32Array()
	for q in range(pairs.size() / 2):
		for d in [[pairs[2 * q], pairs[2 * q + 1]], [pairs[2 * q + 1], pairs[2 * q]]]:
			var a: int = d[0]
			var b: int = d[1]
			if touching[q] == 0 or c.down[a] == 1 or c.down[b] == 1:
				continue
			var s: float = _into(c, a, b)
			if s > _roundoff(c, a):
				drive[a] = maxf(drive[a], c.mass[a] * s / (delta * delta))
				src.append(a)
				dst.append(b)
				wgt.append(s)
	for i in range(n):
		# The whole of his step into the rock: stopping him from that speed takes the same impulse
		# however far short of the margin the tick began. A felled man the step's own backstop
		# held off it has none of his step taken away here, and is still stopped by it.
		var into: float = -c.step[i].dot(rock_way(c, i)) if c.holds[i] == 1 else 0.0
		if into > _roundoff(c, i):
			drive[i] = maxf(drive[i], c.mass[i] * into / (delta * delta))
	var p: SoldierPresses = c.presses
	for e in range(p.from.size()):
		if drive[p.from[e]] == 0.0:
			src.append(p.from[e])
			dst.append(p.to[e])
			wgt.append(p.j[e])
	return [drive, src, dst, wgt]


## The way out of the rock for man `i` of `c`: the way it held him this tick, or the side nearest
## him of its margin where he stands on it, within ON_ROCK; zero off it or not held by it.
static func rock_way(c: SoldierPushBack.Crowd, i: int) -> Vector2:
	if c.rock_n[i] != Vector2.ZERO or c.holds[i] == 0:
		return c.rock_n[i]
	var p: Vector2 = c.pos[i]
	for r: Rect2 in c.group_grown[c.group[i]]:
		if r.grow(ON_ROCK).has_point(p):
			var sides: Array = [[p.x - r.position.x, Vector2.LEFT], [r.end.x - p.x, Vector2.RIGHT],
					[p.y - r.position.y, Vector2.UP], [r.end.y - p.y, Vector2.DOWN]]
			sides.sort_custom(func(x: Array, y: Array) -> bool: return absf(x[0]) < absf(y[0]))
			return sides[0][1]
	return Vector2.ZERO


## How much of man `a`'s own step contact took away toward man `b` of `c`, at most his step. What
## the solver's passes leave of his step as a deeper overlap with b was not let through either.
static func _into(c: SoldierPushBack.Crowd, a: int, b: int) -> float:
	var toward: Vector2 = (c.start[b] - c.start[a]).normalized()
	var t: float = SoldierPushBack.touch(c, a, b)
	var deeper: float = (t - c.pos[a].distance_to(c.pos[b])) \
			- maxf(0.0, t - c.start[a].distance_to(c.start[b]))
	return minf(c.step[a].length(),
			(c.step[a] - (c.pos[a] - c.start[a])).dot(toward) + maxf(0.0, deeper))


static func _roundoff(c: SoldierPushBack.Crowd, i: int) -> float:
	return SoldierPushBack.ROUNDOFF * maxf(1.0, c.pos[i].length())
