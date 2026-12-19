class_name PushBackYield
extends RefCounted
## SoldierPushBack's reading of two comrades in each other's way: who heads for whom, and which
## of them steps aside.

const Crowd = preload("res://scripts/PushBackCrowd.gd")


## Whether man `i` of `c` heads for `j`: his own step `want[i]` has some part toward him.
static func _heads(c: Crowd, i: int, j: int, want: PackedVector2Array) -> bool:
	return want[i].dot(c.start[j] - c.start[i]) > 0.0


## Whether man `i` of `c` still takes some of his own step `want[i]` after stopping short.
static func _gets_on(c: Crowd, i: int, want: PackedVector2Array) -> bool:
	return (c.pos[i] - c.start[i]).dot(want[i]) > 0.0


## Which of men `i` and `j` of `c`, in each other's way, steps aside: the one heading for the
## other when only one is (the walker goes round the man who stands), or, both heading for each
## other, the farther from his own place (the higher index when they are exactly as far, so the
## answer never hangs on the order the pair was found in); -1 when neither heads for the other.
static func _yields(c: Crowd, i: int, j: int, want: PackedVector2Array) -> int:
	var i_heads: bool = _heads(c, i, j, want)
	var j_heads: bool = _heads(c, j, i, want)
	if i_heads and j_heads:
		var i_far: float = c.place[i].length_squared()
		var j_far: float = c.place[j].length_squared()
		if i_far != j_far:
			return i if i_far > j_far else j
		return maxi(i, j)
	if i_heads:
		return i
	if j_heads:
		return j
	return -1
