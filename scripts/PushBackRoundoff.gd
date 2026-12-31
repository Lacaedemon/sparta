class_name PushBackRoundoff
extends RefCounted
## SoldierPushBack's roundoff in a position: the scale every reading of where a man stands takes.
## native/src/ copies this in C++ (native/README.md): change both together.


## The roundoff in a position `p` (SoldierPushBack.ROUNDOFF, a fraction of its distance from the
## origin, and never less than that fraction of one unit).
static func at(p: Vector2) -> float:
	return SoldierPushBack.ROUNDOFF * maxf(1.0, p.length())
