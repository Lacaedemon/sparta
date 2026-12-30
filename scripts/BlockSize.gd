class_name BlockSize
extends RefCounted
## How far a unit's block reaches from its position: in every direction at once (Unit.soldier_block_extent)
## and along its files and ranks (Unit.soldier_block_half_extents), both read off one laying-out of its
## places. A unit of the far tier has no men who move, so its size is worked out again only when its shape
## changes: in a battle of tens of thousands nearly every unit is in that tier on any tick.

var extent: float
var half: Vector2
var _shape: Array = []   # what the size was worked out from; empty while the unit is in the near tier


## The size of `u`'s block as it stands now.
static func of(u: Unit) -> BlockSize:
	var kept: BlockSize = u._block_size
	var shape: Array = _shape_of(u)
	if kept != null and not shape.is_empty() and kept._shape == shape \
			and not u._slot_deal_pending(u.soldiers, shape[1]):
		return kept
	var size := BlockSize.new()
	var slots: PackedVector2Array = u.formation_slots(u.soldiers, false)
	size.extent = SoldierFlock.compute_extent(u, slots)
	size.half = SoldierFlock.compute_half_extents(u, slots)
	size._shape = _kept_shape(u)
	u._block_size = size
	return size


## All that Unit.formation_slots lays the places of a far-tier block out by, or nothing where the places
## may hang on where men stand: a unit of the near tier, or one with a drill under way.
static func _shape_of(u: Unit) -> Array:
	if u.tier != FormationTier.FAR or u.explicatio_drill_active():
		return []
	return [u.soldiers, u.formation_files(u.soldiers), u.in_square(), u._effective_file_major_reform(),
			u.file_pitch_wu(), u.rank_pitch_wu(), u.frontage_anchor_offset, u.is_cavalry,
			u._sim_soldier_file, u._sim_soldier_rank]


## The shape to hold the size by, after the laying-out, which may have dealt the men their files. The
## files and ranks are copied, as an array put in another is shared with it and would change along.
static func _kept_shape(u: Unit) -> Array:
	var shape: Array = _shape_of(u)
	for i in shape.size():
		if shape[i] is PackedInt32Array:
			shape[i] = shape[i].duplicate()
	return shape
