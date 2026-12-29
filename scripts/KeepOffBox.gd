class_name KeepOffBox
extends RefCounted
## A box, squared to its own angle, that a block must keep its whole front clear of on its way
## (RouteRoundBoxes): whether a leg or a turn leaves it the room, and where it turns to go round.

const AXES := [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]

## The box, in the frame turned by `angle`: a field point p lies in it at p.rotated(-angle).
var rect: Rect2
var angle: float
var middle: Vector2   # of the box, on the field
var _reach: float   # from its middle to its corners


func _init(box: Rect2, turned: float) -> void:
	rect = box
	angle = turned
	middle = rect.get_center().rotated(angle)
	grow(0.0)


## Make the box larger by `by` on every side, or smaller again.
func grow(by: float) -> void:
	rect = rect.grow(by)
	_reach = rect.size.length() * 0.5


## Whether the field point `point` is on the box's own ground.
func holds(point: Vector2) -> bool:
	return rect.has_point(point.rotated(-angle))


## Whether any of the field ground inside `outline` is the box's.
func overlaps(outline: PackedVector2Array) -> bool:
	return not Geometry2D.intersect_polygons(corners(), outline).is_empty()


## How much of the field ground inside `outline` is the box's (square wu).
func shared_with(outline: PackedVector2Array) -> float:
	var out: float = 0.0
	for part: PackedVector2Array in Geometry2D.intersect_polygons(corners(), outline):
		for i in range(part.size()):
			out += part[i].cross(part[(i + 1) % part.size()]) * 0.5
	return absf(out)


## The box's corners, on the field, in turn.
func corners() -> PackedVector2Array:
	return Transform2D(angle, Vector2.ZERO) * PackedVector2Array([rect.position,
			Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)])


## Whether the leg from..to of a block that needs `clearance` either side of its centre lies across
## the box. One that comes no nearer the box's middle than its half-diagonal and that room does not.
func across(from: Vector2, to: Vector2, clearance: float) -> bool:
	return Geometry2D.get_closest_point_to_segment(middle, from, to).distance_to(middle) < _reach + clearance \
			and blocks(from.rotated(-angle), to.rotated(-angle), rect, clearance)


## Whether it bars the leg from..to: one that ends on the box's own ground it does not, since the
## block goes as near as it can along that (HaltShort.up_to).
func bars(from: Vector2, to: Vector2, clearance: float) -> bool:
	return not holds(to) and across(from, to, clearance)


## The point of the leg from..to nearest the box's middle.
func nearest_on(from: Vector2, to: Vector2) -> Vector2:
	return Geometry2D.get_closest_point_to_segment(middle, from, to)


## Whether all of it lies behind a block at `point` that marches `way`.
func behind(point: Vector2, way: Vector2) -> bool:
	return AXES.all(func(axis: Vector2) -> bool:
			return (middle + (axis * rect.size * 0.5).rotated(angle) - point).dot(way) <= 0.0)


## Whether the box leaves a block less than `clearance` at `point`.
func crowds(point: Vector2, clearance: float) -> bool:
	return PathField._distance_to_rect(point.rotated(-angle), rect) < clearance - PathField.CLEARANCE_SLACK


## The eight turns about the box at `room` from it. The ground within that room has round corners, and
## the way takes each in two turns of 45 degrees: the corners of the eight-sided figure drawn about
## it, whose sides touch it and never cut it. And where `mark` is so near the box that he could not
## wheel there, as in a gap in a line, the turns level with it, from which he comes straight to it.
func turns(room: float, mark: Vector2) -> PackedVector2Array:
	var near: float = room * tan(PI / 8.0)
	var out := PackedVector2Array()
	for a: Vector2 in AXES:
		var corner: Vector2 = rect.get_center() + a * rect.size * 0.5
		out.append((corner + a * Vector2(room, near)).rotated(angle))
		out.append((corner + a * Vector2(near, room)).rotated(angle))
	var at: Vector2 = mark.rotated(-angle)
	var ground: Rect2 = rect.grow(room)
	if ground.has_point(at) and not rect.has_point(at):
		for end: Vector2 in [ground.position, ground.end]:
			out.append(Vector2(at.x, end.y).rotated(angle))
			out.append(Vector2(end.x, at.y).rotated(angle))
	return out


## Whether a block going from..to comes nearer `box` than `clearance`, or than its nearer end does
## where that is nearer still: a block already too near can go along the box or away, not nearer.
static func blocks(from: Vector2, to: Vector2, box: Rect2, clearance: float) -> bool:
	if PathField.segment_intersects_rect(from, to, box):
		return true
	var room: float = minf(clearance, minf(PathField._distance_to_rect(from, box),
			PathField._distance_to_rect(to, box)) - PathField.CLEARANCE_SLACK)
	for a: Vector2 in AXES:   # off the box, a leg comes nearest it at a corner or at its own end
		var corner: Vector2 = box.get_center() + a * box.size * 0.5
		if corner.distance_to(Geometry2D.get_closest_point_to_segment(corner, from, to)) < room:
			return true
	return false
