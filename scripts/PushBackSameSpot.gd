class_name PushBackSameSpot
extends RefCounted
## SoldierPushBack's way apart for two men standing on the very same spot.

const Crowd = preload("res://scripts/PushBackCrowd.gd")


## The way (unit length) two men standing on the very same spot part, from `j` toward `i`: each
## steps out toward the nearest man of his own unit, as he stood when the tick began, so two men
## of neighbouring blocks that stand on one spot each fall back into their own block. Along a
## fixed direction taken from their indices when that gives no way (two men of one unit, or a
## man with no comrade).
static func _out_of(c: Crowd, i: int, j: int) -> Vector2:
	var way: Vector2 = _to_own(c, i) - _to_own(c, j)
	if way.length_squared() > 0.0:
		return way.normalized()
	return Vector2.RIGHT.rotated(TAU * float((i * 31 + j) % 97) / 97.0)


## The way (unit length) from man `m` to the nearest man of his own unit as the tick began; zero
## for a man with none, or one whose nearest comrades stand at one distance from him, as when they
## stand all round him: no one of them is the nearest, so none is picked by the order they are listed.
static func _to_own(c: Crowd, m: int) -> Vector2:
	var nearest: float = INF
	var way: Vector2 = Vector2.ZERO
	for k in range(c.start.size()):
		if k == m or c.group[k] != c.group[m]:
			continue
		var off: Vector2 = c.start[k] - c.start[m]
		var d_sq: float = off.length_squared()
		if d_sq <= SoldierPushBack.COINCIDENT * SoldierPushBack.COINCIDENT or d_sq > nearest:
			continue
		way = off.normalized() if d_sq < nearest else Vector2.ZERO
		nearest = d_sq
	return way
