class_name PushBackYield
extends RefCounted
## SoldierPushBack's reading of two comrades in each other's way, as one of them reads it: who
## heads for whom, and which of them should step aside.

const Crowd = preload("res://scripts/PushBackCrowd.gd")


## Whether man `i` of `c` heads for `j`, as man `by` reads it: `i`'s step `want[i]` has some part
## toward him, and he is not on his own place already (PushBackDoubt._on_place), where he has
## nowhere to go.
static func _heads(c: Crowd, i: int, j: int, want: PackedVector2Array, delta: float,
		by: int) -> bool:
	return want[i].dot(c.start[j] - c.start[i]) > 0.0 and not PushBackDoubt._on_place(c, i, delta, by)


## Whether man `i` of `c` still takes some of his own step `want[i]` after stopping short.
static func _gets_on(c: Crowd, i: int, want: PackedVector2Array) -> bool:
	return (c.pos[i] - c.start[i]).dot(want[i]) > 0.0


## Which of man `m` of `c` and comrade `o` in his way should step aside, as `m` reads it: the one
## heading for the other when only one is (the walker goes round the man who stands), or, both
## heading for each other, the farther from his own place, `m` himself when they are as far (so
## each of two men as far steps aside); -1 when neither heads for the other. `m` reads his own
## step `want` and way to his place, and `o`'s step as he saw him going on the last tick, `saw`,
## and `o`'s way to his place as he saw it then (Crowd.way_seen).
static func _yields(c: Crowd, m: int, o: int, want: PackedVector2Array, saw: PackedVector2Array,
		delta: float) -> int:
	var m_heads: bool = _heads(c, m, o, want, delta, m)
	var o_heads: bool = _heads(c, o, m, saw, delta, m)
	if m_heads and o_heads:
		return m if c.place[m].length_squared() >= c.seen_place[o].length_squared() else o
	if m_heads:
		return m
	if o_heads:
		return o
	return -1
