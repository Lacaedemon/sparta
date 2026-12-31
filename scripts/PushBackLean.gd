class_name PushBackLean
extends RefCounted
## SoldierPushBack's lean: a man leans on a comrade in his way who did not give way to his touch.
## In battle the ranks behind press the men in front with the weight of their bodies (Polybius
## 18.30); on the drill ground a rank halts at its distance behind one that has halted. A man
## tells the two apart by what he felt on the last tick, never by his unit's state: a comrade he
## felt held fast against him then (Crowd.held_last), his body bearing on him the way something held
## that comrade from in front (a foe, the rock, a file held fast: SoldierPressStop), did not yield
## to his touch. The man then does not stop short of that comrade (PushBackStopShort) nor brake for
## him (PushBackAhead): he drives his step into him, and contact parts them as it parts any shove,
## so the file's push passes down through its front man (SoldierSqueeze). A comrade nothing held
## gives way to him, and he stops short of him and keeps his pace.

const Crowd = preload("res://scripts/PushBackCrowd.gd")


## Whether man `i` of `c` leans on comrade `j`: he felt `j` held fast against him on the last tick.
static func leans(c: Crowd, i: int, j: int) -> bool:
	return c.held_last[i].has(j)
