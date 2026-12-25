class_name FilesLostPlaces
extends RefCounted
## A block whose files have fallen back to pass a gap (FilesFallBack) and which then turns about, or to a
## flank, deals its men's ranks and files afresh, so none knows the place he left. It stays on its narrow
## front, for it may stand in the gap, and forms on its own front as any block does once there is room
## (GapPassage). No source tells of it: it is the sim's own reading.


## The men of `unit` no longer know the places they fell back from.
static func lose(unit: Unit) -> void:
	unit._fronts_before = unit._fronts_before.slice(0, 1)
	unit._sim_soldier_fell_back = PackedByteArray()
	unit._coming_up_from = 0


## Whether those of `unit` who would come up next do not know their places.
static func lost(unit: Unit) -> bool:
	var last: int = 1 << (unit._fronts_before.size() - 1)
	return not Array(unit._sim_soldier_fell_back).any(func(marks: int) -> bool: return marks & last)


## `unit` forms on the front it had, its men taking the places nearest them.
static func form_afresh(unit: Unit) -> void:
	var ordered: int = unit._override_before
	unit.set_frontage(unit._fronts_before[-1])
	unit.frontage_override = ordered


## Whether no man of `unit` stands out to the side of its front by more than a file's width. One behind it,
## whose way to his place his comrades bar, follows it and is in nobody's way.
static func in_column(unit: Unit) -> bool:
	var to_block := Transform2D(unit.soldier_block_world_angle(), unit.position).affine_inverse()
	var wide: float = NarrowWay.extents(unit, 0).x + unit.file_pitch_wu()
	return Array(unit._sim_soldier_pos).all(func(at: Vector2) -> bool: return absf((to_block * at).x) <= wide)
