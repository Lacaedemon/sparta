class_name WayPastRocks
extends RefCounted
## The ways to one goal past several rocks, for a block of one size. Its leader weighs whole ways,
## corner by corner to the end, so he does not make for a gap his block cannot pass and turn back.

# A corner this much further along by the whole way is as good: he makes for the one nearer the end.
const AS_GOOD := 1.0   # tuned in wu, solver epsilon

var _rocks: Array[Rect2]
var _goal: Vector2
var _wide: float       # room for the block however it is turned
var _least: float      # room for its front alone, as it follows its leader through
var _tight_cost: float
var _inner: Rect2      # the field, less the room his front takes up beside its edge
var _marks: Array[Vector2] = []        # the goal, then the corners of the rocks a block can stand at
var _left: Array = []         # the way still to go from each


## `standoff` is how far outside its room a corner stands, so it can be walked to. A leg with room
## for the front alone counts `tight_cost` times its length: he goes round for a way with room.
func _init(goal: Vector2, rocks: Array[Rect2], field: Rect2, wide: float, least: float,
		standoff: float, tight_cost: float = 2.0) -> void:
	_rocks = rocks
	_goal = goal
	_wide = wide
	_tight_cost = tight_cost
	# To a goal in among rocks that leave less room than that, he goes in as wide as they let him.
	for least_there: float in [minf(least, wide), minf(least, _room_beside(goal).min()), 0.0]:
		_least = maxf(0.0, least_there)
		_mark_corners(field, standoff)
		_reckon()
		if _left.any(func(left: float) -> bool: return left > 0.0 and left < INF):
			break


func _mark_corners(field: Rect2, standoff: float) -> void:
	_marks = [_goal]
	_inner = field.grow(-minf(_least, field.size[field.size.min_axis_index()] / 2.0))
	for room: float in [_wide, _least]:
		for rock in _rocks:
			var g: Rect2 = rock.grow(room + standoff)
			for i in 4:
				var c: Vector2 = (g.position + g.size * Vector2(i & 1, i >> 1)).clamp(_inner.position, _inner.end)
				if not _rocks.any(func(r: Rect2) -> bool: return r.grow(_least).has_point(c)):
					_marks.append(c)


## The mark to make for from `from`, moved off by `lane` where it is a corner; INF where no way is open.
func next_mark(from: Vector2, lane: float = 0.0) -> Vector2:
	var best: int = -1
	var best_way: float = INF
	for i in _marks.size():
		var way: float = _leg(from, _marks[i], from) + _left[i]
		# On a corner the next one is as good a way, and he has to go on to it.
		if way < best_way - AS_GOOD or (is_finite(way) and way < best_way + AS_GOOD and _left[i] < _left[best]):
			best = i
			best_way = way
	return Vector2.INF if best < 0 else (_goal if best == 0 else _beside(_marks[best], from, lane))


## The point `lane` to the side of a corner, clear of its rock, less far off it as he comes up: only
## where every step he takes that way leaves him the same view of the corner itself.
func _beside(mark: Vector2, from: Vector2, lane: float) -> Vector2:
	var off: float = clampf(lane, -from.distance_to(mark) * 0.5, from.distance_to(mark) * 0.5)
	var beside: Rect2 = _rocks[_room_beside(mark).find(_room_beside(mark).min())]
	var moved := RoundRock.lane_corner(mark, (_goal - from).orthogonal().normalized() * off, beside.get_center()) \
			.clamp(_inner.position, _inner.end)
	var room: float = _wide if _open(from, mark, from, _wide) else _least
	return moved if _open(from, moved, from, room) and _open(moved, mark, Vector2.INF, room) else mark


## How far each mark still is from the goal, by the cheapest way.
func _reckon() -> void:
	_left = _marks.map(func(mark: Vector2) -> float: return 0.0 if mark == _goal else INF)
	var ahead: Array = range(_marks.size())
	while not ahead.is_empty():
		var near: int = ahead.reduce(func(a: int, b: int) -> int: return b if _left[b] < _left[a] else a)
		ahead.erase(near)
		for i: int in ahead:
			_left[i] = minf(_left[i], _left[near]
					+ _leg(_marks[i], _marks[near], _goal if near == 0 else Vector2.INF))


## What the leg a..b costs him: its length, more where it leaves only the least room, INF where a rock
## bars it. At `tight`, where he stands or is sent, there is no more room than there is.
func _leg(a: Vector2, b: Vector2, tight: Vector2) -> float:
	if _open(a, b, tight, _wide):
		return a.distance_to(b)
	return a.distance_to(b) * _tight_cost if _open(a, b, tight, _least) else INF


func _open(a: Vector2, b: Vector2, tight: Vector2, room: float) -> bool:
	var there: Array = _room_beside(tight) if tight.is_finite() else []
	return not range(_rocks.size()).any(func(i: int) -> bool:
		var left: float = minf(room, there[i]) if there else room
		return PathField.segment_intersects_rect(a, b, _rocks[i].grow(maxf(0.0, left))))


func _room_beside(point: Vector2) -> Array:
	return _rocks.map(func(r: Rect2) -> float: return PathField._grow_room(point, r) - PathField.CLEARANCE_SLACK)
