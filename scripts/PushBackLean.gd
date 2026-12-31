class_name PushBackLean
extends RefCounted
## SoldierPushBack's lean: a man leans on a comrade in his way who did not give way to his touch.
## In battle the ranks behind press the men in front with the weight of their bodies (Polybius
## 18.30); on the drill ground a rank halts at its distance behind one that has halted. A man
## tells the two apart by what he felt on the last tick, never by his unit's state: a comrade he
## felt held fast against him then (Crowd.held_last), his body bearing on him the way something held
## that comrade from in front (a foe, the rock, a file held fast: SoldierPressStop), did not yield
## to his touch that way (Crowd.held_last_way). The part of his step and of his speed that goes
## that way he drives into him, and contact parts them as it parts any shove, so the file's push
## passes down through its front man (SoldierSqueeze). The rest he gives up as for any comrade,
## since nothing holds him that way: he brakes for him (PushBackBrake) and stops short of him
## (PushBackStopShort). A comrade nothing held gives way to him, and he stops short of him and
## keeps his pace.

const Crowd = preload("res://scripts/PushBackCrowd.gd")


## The unit way man `i` of `c` leans on comrade `j`: the way he felt `j` held fast against him on
## the last tick; Vector2.ZERO when he does not lean on him.
static func way(c: Crowd, i: int, j: int) -> Vector2:
	var k: int = c.held_last[i].find(j)
	return c.held_last_way[i][k] if k >= 0 else Vector2.ZERO


## The part of `v` that goes the way `w` (a unit way, or zero): none when it goes against it.
static func part(v: Vector2, w: Vector2) -> Vector2:
	return w * maxf(0.0, v.dot(w))
