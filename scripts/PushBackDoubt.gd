class_name PushBackDoubt
extends RefCounted
## SoldierPushBack's men in doubt (PushBackFollow): who they are, and which of their steps after
## their leaders they give up.

const Crowd = preload("res://scripts/PushBackCrowd.gd")


## Each man of `c` in doubt, 1 for a man: those `taken` marks, and each man who stopped short of a
## comrade (`cut`, over `pairs`) and whose step no longer carries him toward his own place
## (PushBackFollow._follow).
static func _in_doubt(c: Crowd, pairs: PackedInt32Array, cut: PackedByteArray,
		taken: PackedByteArray) -> PackedByteArray:
	var n: int = c.pos.size()
	var doubt := taken.duplicate()
	doubt.resize(n)
	for k in range(pairs.size()):
		var m: int = pairs[k]
		if cut[k] == 1 and c.place[m] != Vector2.ZERO \
				and (c.pos[m] - c.start[m]).dot(c.place[m]) <= 0.0:
			doubt[m] = 1
	return doubt


## Each man of `c` whose step after his leader (`moved`) would bring him nearer than touching to a
## comrade of `pairs` gives it up whole (PushBackFollow._follow).
static func _give_up_steps(c: Crowd, pairs: PackedInt32Array, moved: PackedByteArray) -> void:
	var n: int = c.pos.size()
	var held := PackedByteArray()
	held.resize(n)
	for k in range(0, pairs.size(), 2):
		for side in range(2):
			var i: int = pairs[k + side]
			var j: int = pairs[k + 1 - side]
			if moved[i] == 0 or held[i] == 1 or j == c.leader[i] or c.team[i] != c.team[j] \
					or c.down[j] == 1:
				continue
			var t: float = PushBackTouch.touch(c, i, j)
			var d_sq: float = c.pos[i].distance_squared_to(c.start[j])
			if d_sq < t * t and d_sq < c.start[i].distance_squared_to(c.start[j]):
				held[i] = 1
	for m in range(n):
		if held[m] == 1:
			c.pos[m] = c.start[m]
			c.vel[m] = Vector2.ZERO
