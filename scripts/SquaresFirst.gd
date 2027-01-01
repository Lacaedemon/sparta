class_name SquaresFirst
extends RefCounted
## A block ordered to widen by the drill (Unit.set_frontage, the explicatio) while its files do not run
## the way its men face. The men file off by their own files, each behind the man in front of him, so
## the drill is dealt in the frame the men stand in now:
## - A block that has turned about where it stood is led by the men who are now in front. Its files keep
##   their men, and each man counts his place in his file, and his file in the line, from the new front.
##   Nobody walks for it.
## - A block whose ranks stand askew, or are still coming round after a halt or a turn, dresses first and
##   files off once its ranks are square: the order waits (Unit._widens_when_square), and lapses if the
##   block marches, fights, is given another drill or changes its width meanwhile.
## A block that stands turned a quarter off its files has its ranks where its files should be, so
## doubling its files would not widen it; it is no case of this.

## A grid turned less than this off the heading is square to it, to float rounding (rad).
const SQUARE_EPS: float = 1.414e-3


## Whether the files of `unit` run the way its men face, front to front.
static func is_square(unit: Unit) -> bool:
	return absf(wrapf(unit.grid_fold(), -PI, PI)) < SQUARE_EPS


## Whether the ranks of `unit` are coming round after its heading, or wait to, and will then stand
## square to it or a half-turn off it. A block that stands askew with nothing to bring it round is told
## to dress here, as any march order would tell it (Unit._square_fold_for_order).
static func dresses(unit: Unit) -> bool:
	if not (is_square(unit) or turned_about(unit) or under_way(unit) or _near_quarter(unit)):
		unit._square_fold_for_order(true)
	return under_way(unit)


static func under_way(unit: Unit) -> bool:
	return unit._resquare_pending or (unit._grid_lag != 0.0 and not _near_quarter(unit))


## Whether `unit` stands a half-turn off its files, its ranks at rest.
static func turned_about(unit: Unit) -> bool:
	return unit._grid_lag == 0.0 and not unit._resquare_pending \
			and absf(wrapf(unit._formation_angle, -PI, PI)) > PI - SQUARE_EPS


static func _near_quarter(unit: Unit) -> bool:
	return absf(absf(wrapf(unit._formation_angle, -PI, PI)) - PI * 0.5) <= Unit.QUARTER_REDEAL_BAND


## Count the files and ranks of a block that has turned about from the men now in front, `files` wide,
## and return the anchor shift `anchor_offset` (Unit.frontage_anchor_offset), given in the frame it
## leaves, in the new one: what the block's own shift was changes sides with it.
static func count_from_new_front(unit: Unit, files: int, anchor_offset: float) -> float:
	unit._bake_formation_mirror()
	var stood: float = unit.frontage_anchor_offset
	unit._formation_angle = 0.0
	unit._absorbed_fold = 0.0
	unit._drill_turn_fold = 0.0
	unit.frontage_anchor_offset = -stood
	unit._file_assignment_files = -1   # dealt from where the men stand, across the way they face
	unit._ensure_file_assignment(unit.soldiers, files)
	unit._render_dirty = true
	return anchor_offset - 2.0 * stood


## The widen that waits on `unit` coming square (Unit._widens_when_square) goes on once it has, and
## lapses when the block has turned to something else.
static func step(unit: Unit) -> void:
	var then: Dictionary = unit._widens_when_square
	if then.has("marching"):
		MarchingExplicatio.step(unit)
		return
	if then.is_empty() or (under_way(unit) and holds(unit)):
		return
	unit._widens_when_square = {}
	if holds(unit) and UnitFormation.frontage(unit) == int(then["from"]):
		unit._after_opening(then)


## Whether `unit` still stands with nothing else to do.
static func holds(unit: Unit) -> bool:
	return unit.state == Unit.State.IDLE and not unit.has_move_target and not unit.is_engaged() \
			and not unit.is_maneuver_turning() and not unit.in_square()
