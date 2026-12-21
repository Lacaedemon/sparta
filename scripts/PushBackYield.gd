class_name PushBackYield
extends RefCounted
## SoldierPushBack's reading of a man in a comrade's way: whether he heads for him, and whether he
## still gets on after stopping short.

const Crowd = preload("res://scripts/PushBackCrowd.gd")


## Whether man `i` of `c` heads for `j`: his own step `want[i]` has some part toward him, and he is
## not on his own place already (PushBackDoubt._on_place), where he has nowhere to go.
static func _heads(c: Crowd, i: int, j: int, want: PackedVector2Array, delta: float) -> bool:
	return want[i].dot(c.start[j] - c.start[i]) > 0.0 and not PushBackDoubt._on_place(c, i, delta)


## Whether man `i` of `c` still takes some of his own step `want[i]` after stopping short.
static func _gets_on(c: Crowd, i: int, want: PackedVector2Array) -> bool:
	return (c.pos[i] - c.start[i]).dot(want[i]) > 0.0
