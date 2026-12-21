class_name RouteRoundBoxes
extends AStar2D
## The shortest way past a set of boxes (KeepOffBox) for a block that must keep its whole front clear
## of every one: AStar2D's, over the start, the goal and the turns about the boxes, where a leg a box
## lies across cannot be taken. Most boxes are nowhere near the way, so one is only looked at once it
## lies across the shortest way past those looked at so far, or crowds a turn of it.

const START := 0
const GOAL := 1

## The room the block needs either side of its centre at a turn, and on a leg it fronts along.
var clearance: float
var _held: Callable   # and on a leg, by its course, if it holds its front
var corner_clearance: float   # and the room its turns are laid out at, since it wheels there
var _field: Rect2   # where its centre can turn
var boxes: Array[KeepOffBox] = []
var _next_id: int = GOAL
var rounded: Array[KeepOffBox] = []   # the boxes looked at for the last way found, in turn
# How many of `rounded` each leg is known to be clear of, by its two ends; -1 with one across it.
var _clear_of: Dictionary[Vector2i, int] = {}


func _init(room: float, wheel: float, field: Rect2, held := Callable()) -> void:
	clearance = room
	_held = held
	corner_clearance = wheel
	_field = field.grow(-room)


## The room it needs either side on the leg from..to, rounding apart: a leg along a box touches its turns.
func room_on(from: Vector2, to: Vector2) -> float:
	return minf(clearance if _held.is_null() else _held.call(to - from), corner_clearance - PathField.CLEARANCE_SLACK)


## Keep off `rect`, a box in the frame turned by `angle`.
func add(rect: Rect2, angle: float) -> KeepOffBox:
	boxes.append(KeepOffBox.new(rect, angle))
	return boxes[-1]


## The points to head for in turn from `from` to `goal`, `goal` the last; empty where there is no way.
func find(from: Vector2, goal: Vector2) -> PackedVector2Array:
	add_point(START, from)
	add_point(GOAL, goal)
	connect_points(START, GOAL)
	while true:
		var ids: PackedInt64Array = get_id_path(START, GOAL)
		var points := PackedVector2Array(Array(ids).map(get_point_position))
		var found: bool = range(1, ids.size()).all(func(i: int) -> bool: return not _shut(ids[i - 1], ids[i]))
		# With no way by the turns of those looked at, one may yet lead by another's.
		var more: Array[KeepOffBox] = boxes.filter(func(b: KeepOffBox) -> bool:
				return not rounded.has(b) and (not found or _in_the_way(b, points)))
		if more.is_empty():
			return points.slice(1) if found else PackedVector2Array()
		for box in more:
			_look_at(box)
	return PackedVector2Array()


## Whether `box` lies across a leg of the way through `points`, or crowds a turn of it.
func _in_the_way(box: KeepOffBox, points: PackedVector2Array) -> bool:
	return range(1, points.size()).any(func(i: int) -> bool:
			return box.bars(points[i - 1], points[i], room_on(points[i - 1], points[i])) \
					or (i < points.size() - 1 and box.crowds(points[i], clearance)))


## Take `box` into account: drop the turns it crowds, and bring in its own, those on the field that no
## box looked at crowds.
func _look_at(box: KeepOffBox) -> void:
	rounded.append(box)
	for id in get_point_ids():
		if id > GOAL and box.crowds(get_point_position(id), clearance):
			remove_point(id)
	for turn in box.turns(corner_clearance, get_point_position(GOAL)):
		if not _field.has_point(turn) or rounded.any(
				func(b: KeepOffBox) -> bool: return b.crowds(turn, clearance)):
			continue
		var others: PackedInt64Array = get_point_ids()
		_next_id += 1
		add_point(_next_id, turn)
		for other in others:
			connect_points(_next_id, other)


## Whether a box looked at lies across the leg between two points.
func _shut(a: int, b: int) -> bool:
	var leg := Vector2i(mini(a, b), maxi(a, b))
	var k: int = _clear_of.get(leg, 0)
	if k < 0 or k == rounded.size():
		return k < 0
	var ends: Array[Vector2] = [get_point_position(a), get_point_position(b)]
	var room: float = room_on(ends[0], ends[1])
	while k >= 0 and k < rounded.size():
		k = -1 if rounded[k].bars(ends[0], ends[1], room) else k + 1
	_clear_of[leg] = k
	return k < 0


func _compute_cost(a: int, b: int) -> float:
	return INF if _shut(a, b) else get_point_position(a).distance_to(get_point_position(b))
