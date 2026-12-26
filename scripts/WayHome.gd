class_name WayHome
extends RefCounted
## A man on his way back to his place by himself (SoldierPursuitStep.riding_back), a rider from a chase
## or a man of a rallied unit, finds his own way round the rock and the deep water between him and it.
## He looks for it once a reaction time, as he looks for a runner (SoldierTakeUp.look_round), and again
## when he comes to a corner. The shortest way is the sim's reading: the sources reached do not say how a
## scattered man picks his way back.

## What Unit._sim_rounds holds for a man with nothing between him and his place.
const STRAIGHT := Vector2.INF
## How far off the rock a man turns a corner, in radii of his body: a body's breadth, so that he does not
## scrape round its very edge.
const CORNER_BERTH: float = 2.0


## Man `i` of `unit` sets off back: he has not looked for his way yet.
static func sets_off(unit: Unit, i: int) -> void:
	if i < unit._sim_rounds.size():
		unit._sim_rounds[i] = STRAIGHT


## What man `i` of `unit` goes on now: `straight`, unless he is on his way back to `place` and has a corner
## to go round first. Then it is toward that corner, and as long as all the way he has left at least, so
## that he does not pull up for the corner.
static func leg(unit: Unit, i: int, place: Vector2, straight: Vector2) -> Vector2:
	var field: PathField = PathField.for_unit(unit)
	if field == null or not field.has_block_terrain() or unit.pulling_up(i) \
			or not SoldierPursuitStep.riding_back(unit, i):
		return straight
	var n: int = unit._sim_soldier_pos.size()
	while unit._sim_rounds.size() < n:   # the men of a reserve joined since have no corner to go round yet
		unit._sim_rounds.append(STRAIGHT)
	var here: Vector2 = unit._sim_soldier_pos[i]
	var corner: Vector2 = unit._sim_rounds[i]
	var goal: Vector2 = open_ground(unit, field, place)
	if (SoldierFlight.tick + i) % unit.rout_reaction_ticks() == 0 \
			or (corner != STRAIGHT and here.distance_to(corner) <= unit.soldier_body_radius()):
		corner = next_corner(field, here, goal, unit.soldier_body_radius())
		unit._sim_rounds[i] = corner
	if corner == STRAIGHT:
		return straight if goal == place else goal - here
	return here.direction_to(corner) * (here.distance_to(corner) + corner.distance_to(goal))


## The first corner a man who needs `room` either side of him goes round on the shortest way over `field`
## from `here` to `goal`, or STRAIGHT with none in his way, or with no way there.
static func next_corner(field: PathField, here: Vector2, goal: Vector2, room: float,
		berth: float = CORNER_BERTH) -> Vector2:
	var closed: Array[KeepOffBox] = []
	for rect in field.block_rects():
		closed.append(KeepOffBox.new(rect, 0.0))
	if not closed.any(func(box: KeepOffBox) -> bool: return box.bars(here, goal, room)):
		return STRAIGHT
	var ways := RouteRoundBoxes.new(room, berth * room, field.field_bounds())
	ways.boxes = closed
	var points: PackedVector2Array = ways.find(here, goal)
	return points[0] if points.size() > 1 else STRAIGHT


## Whether man `i` of `unit` stands in `place`: within his body's radius of it, or of the open ground
## nearest it where rock or deep water lies on it.
static func is_home(unit: Unit, i: int, place: Vector2) -> bool:
	return unit._sim_soldier_pos[i].distance_to(open_ground(unit, PathField.for_unit(unit), place)) \
			<= unit.soldier_body_radius()


## The ground nearest `place` on `field` that a man of `unit` can stand on.
static func open_ground(unit: Unit, field: PathField, place: Vector2) -> Vector2:
	if field == null or not field.has_block_terrain():
		return place
	return PathField.push_out_of_rects(place, field.grown_block_rects(unit.soldier_body_radius()), 4,
			field.field_bounds())
