class_name OwnGround
extends RefCounted
## What the ground under his own feet does to each man of a formed block. The block sets the pace;
## each man makes what of it his own ground lets him, and pays for it in his own stamina. Where some
## of the men are in the brush and the rest are not, those in it fall behind and those who keep on
## them stay back with them, so the line bends without anyone ordering it to.


## The share of his firm-ground pace each of `unit`'s first `n` men makes where he stands
## (PathField.speeds_at); empty where none of them is slowed.
static func shares(unit: Unit, n: int) -> PackedFloat32Array:
	var field: PathField = PathField.for_unit(unit)
	return PackedFloat32Array() if field == null else field.speeds_at(unit._sim_soldier_pos, n)


## The fastest a man of `unit` goes to keep his place, on ground that leaves him `share` of his
## pace: he works as hard for it as at a jog, or at the block's own pace where that is quicker
## (`own_pace`, the pace of a rider on his way home, if he is one).
static func pace(unit: Unit, share: float, own_pace: float = 0.0) -> float:
	return maxf(maxf(unit.jog_speed, unit._current_speed), own_pace) * share
