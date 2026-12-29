class_name LineFront
extends RefCounted
## The word that a line of blocks ordered off together keeps its front. Each block marches by itself, and one
## sent off on a slant wheels onto its way first. Blocks that stand side by side would each wheel into
## the next so, and come to stand among its men. The commander of a line sees that as he gives the order,
## and has it go aslant as it stands, every block with its front kept (Order.line_front), so that the
## line arrives as it set off. No source held here says how such a line was led: this is the sim's own reading.

## A way farther off the front than this is no slant: the blocks turn to it (UnitManeuver.drill_for, GuideFlank).
const SLANT := PI * 0.25


## Whether `units`, whose middle (`centre`) is ordered to `dest`, are to keep their front: two of those who
## march there on foot in line (goes_aslant) would share ground there, each on the front of its way, and
## share none as they stand.
static func is_kept(units: Array[Unit], centre: Vector2, dest: Vector2) -> bool:
	var shift: Vector2 = dest - centre
	var line: Array[Unit] = units.filter(func(u: Unit) -> bool: return goes_aslant(u, shift))
	for i in line.size():
		for j in i:
			if _share(line[i], line[j], shift.angle() + PI * 0.5, shift.angle() + PI * 0.5) \
					and not _share(line[i], line[j], line[i].soldier_block_world_angle(), line[j].soldier_block_world_angle()):
				return true
	return false


## Whether `u`, sent off by `shift`, marches there on a slant, rather than by a drill of its own.
static func goes_aslant(u: Unit, shift: Vector2) -> bool:
	return absf(u.facing.angle_to(shift)) < SLANT and not GuideFlank.stands_turned(u) \
			and UnitManeuver.drill_for(u, shift) == UnitManeuver.Drill.MARCH


## Whether `u` has been told to keep its line's front, and does on a leg that goes by `way`.
static func holds(u: Unit, way: Vector2) -> bool:
	return u.current_order != null and u.current_order.line_front != Vector2.ZERO \
			and absf(u.current_order.line_front.angle_to(way)) < SLANT


## Whether the ground of the two overlaps, as far apart as they stand, their ranks along `a` and `b`. They
## are to keep as far apart there.
static func _share(u: Unit, f: Unit, a: float, b: float) -> bool:
	return GroupMarksApart.shared(u, u.position, a, f, f.position, b) > OrderFootprint.AREA_SLACK
