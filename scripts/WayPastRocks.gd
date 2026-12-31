class_name WayPastRocks
extends RefCounted
## The ways to one goal past several rocks, for a block of one size. Its leader weighs whole ways,
## corner by corner to the end, so he does not make for a gap his block cannot pass, find it shut,
## turn back, and make for it again. One rock alone is PathField's own reckoning.

# A corner this much further along by the whole way is as good: he makes for the one nearer the end.
const AS_GOOD := 1.0   # tuned in wu, solver epsilon

var _rocks: Array[Rect2]
var _goal: Vector2
var _wide: float       # room for the block however it is turned
var _least: float      # room for its front alone, as it follows its leader through
var _tight_cost: float
var _marks := PackedVector2Array()        # the goal, then the corners he may go by
var _left := PackedFloat32Array()         # the way still to go from each


## `standoff` is how far outside its room a corner stands, so it can be walked to. A leg with room
## for the front alone counts `tight_cost` times its length: he goes round for a way with room.
func _init(goal: Vector2, rocks: Array[Rect2], field: Rect2, wide: float, least: float,
		standoff: float, tight_cost: float = 2.0) -> void:
	_rocks = rocks
	_goal = goal
	_wide = wide
	_least = minf(least, wide)
	_tight_cost = tight_cost
	_marks.append(goal)
	for room: float in [_wide, _least]:
		for rock in rocks:
			var g: Rect2 = rock.grow(room + standoff)
			for c: Vector2 in [g.position, Vector2(g.end.x, g.position.y), g.end, Vector2(g.position.x, g.end.y)]:
				if field.has_point(c) and not rocks.any(func(r: Rect2) -> bool: return r.grow(_least).has_point(c)):
					_marks.append(c)
	_reckon()


## The mark to make for from `from`, moved off by `lane` where it is a corner and that leaves it in
## reach; INF where no way is open.
func next_mark(from: Vector2, lane: float = 0.0) -> Vector2:
	var best: int = -1
	var best_way: float = INF
	for i in _marks.size():
		var way: float = _leg(from, _marks[i], from) + _left[i]
		# On a corner the next one is as good a way, and he has to go on to it.
		if is_finite(way) and (way < best_way - AS_GOOD
				or (way < best_way + AS_GOOD and _left[i] < _left[best])):
			best = i
			best_way = way
	if best < 0:
		return Vector2.INF
	if best == 0 or lane == 0.0:
		return _marks[best]
	var beside: Rect2 = _rocks[0]
	for rock in _rocks:
		if PathField._grow_room(_marks[best], rock) < PathField._grow_room(_marks[best], beside):
			beside = rock
	var moved: Vector2 = RoundRock.lane_corner(_marks[best],
			(_goal - from).orthogonal().normalized() * lane, beside.get_center())
	return moved if is_finite(_leg(from, moved, from)) else _marks[best]


## How far each mark still is from the goal, by the cheapest way.
func _reckon() -> void:
	_left.resize(_marks.size())
	_left.fill(INF)
	_left[0] = 0.0
	var done: Dictionary = {}
	while done.size() < _marks.size():
		var near: int = -1
		for i in _marks.size():
			if not done.has(i) and (near < 0 or _left[i] < _left[near]):
				near = i
		done[near] = true
		for i in _marks.size():
			if not done.has(i):
				_left[i] = minf(_left[i], _left[near]
						+ _leg(_marks[i], _marks[near], _goal if near == 0 else Vector2.INF))


## What the leg a..b costs him: its length where it leaves the wide room beside every rock, more
## where it leaves only the least, INF where a rock bars it. At `tight`, where he stands or is sent,
## there is no more room than there is.
func _leg(a: Vector2, b: Vector2, tight: Vector2) -> float:
	if _open(a, b, tight, _wide):
		return a.distance_to(b)
	return a.distance_to(b) * _tight_cost if _open(a, b, tight, _least) else INF


func _open(a: Vector2, b: Vector2, tight: Vector2, room: float) -> bool:
	return not _rocks.any(func(rock: Rect2) -> bool:
		var left: float = room if not tight.is_finite() \
				else minf(room, PathField._grow_room(tight, rock) - PathField.CLEARANCE_SLACK)
		return PathField.segment_intersects_rect(a, b, rock.grow(maxf(0.0, left))))
