class_name SoldierSqueezeLinks
extends RefCounted
## The links SoldierSqueeze passes force across, read from a crowd once contact is done, and what
## each man drives with.
##
## A man drives into a body touching him when his own step this tick would have taken him into it
## where it ended up (beyond the roundoff of a position): men walking together, or a man stopping
## short, drive into nobody. He drives with the force stopping his step took: his mass times his
## step's speed, over delta. Men stop against each other down the whole press
## (SoldierPushBack._stop_closing), so a file standing in a press steps each tick with the speed
## its legs give it in a tick (accel * delta): each man of it drives with mass * accel, his
## strength, and a blow struck at speed with what stopping that speed takes. A man also drives when
## his step goes into the rock. He links to each body he drives into, in the share his step went
## into it. A man not driving links to the men he pressed (Crowd.press_*, in the shares the
## parting took), so what is shoved through him passes on. A felled man is in no body link.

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
			var s: float = SoldierPushBack.touch(c, a, b) - (c.start[a] + c.step[a]).distance_to(c.pos[b])
			if s > _roundoff(c, a):
				drive[a] = c.mass[a] * c.step[a].length() / (delta * delta)
				src.append(a)
				dst.append(b)
				wgt.append(s)
	for i in range(n):
		if drive[i] == 0.0 and c.holds[i] == 1 and -c.step[i].dot(rock_way(c, i)) > _roundoff(c, i):
			drive[i] = c.mass[i] * c.step[i].length() / (delta * delta)
	for e in range(c.press_from.size()):
		if drive[c.press_from[e]] == 0.0:
			src.append(c.press_from[e])
			dst.append(c.press_to[e])
			wgt.append(c.press_j[e])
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


static func _roundoff(c: SoldierPushBack.Crowd, i: int) -> float:
	return SoldierPushBack.ROUNDOFF * maxf(1.0, c.pos[i].length())
