class_name OpensAway
## Which file stands as a block opens out beside rock, or a friend who stands (GroundTaken), to drill from open order (Unit._begin_opening), and as
## a block in open order widens (Unit.set_frontage). Ordered about the middle, each wing opens outward, and with rock in the way of
## one wing its files never get their distance. The leader of the file on that flank sees the rock beside
## him, so his file stands and the rest open away from it, as from a corner file in Aelian 33 (Bingham,
## 1616, p. 141): "the rightwing-corner-file to stand (for it hath the right place already) and the rest
## proceeding on to the Target". That a block does so for want of ground is the sim's own reading: no source
## found says what one did. Pure.


## The flank `unit` holds (UnitFormation.Anchor) as it opens out and widens to `files` files, `held` in the
## order. A flank the order names is held; so is the middle, unless one wing only is barred
## and the ground on the other side has room for all of them, or, where it has not, room for the files the
## block has now: they open out first, and those that then find no ground stay as they are (LeavesRoom).
static func held(unit: Unit, files: int, held_flank: int) -> int:
	if held_flank != UnitFormation.Anchor.CENTRE:
		return held_flank
	var now: float = NarrowWay.extents(unit, 0).x
	var pitch: float = unit.file_pitch_wu() * Unit.LOOSE_SPACING_SCALE / Unit.spacing_scale_for_mode(unit.formation_mode)
	var taken: Array[KeepOffBox] = GroundTaken.by(unit, pitch)
	for n: int in [files, UnitFormation.frontage(unit)]:
		var wide: float = n * pitch
		for flank: int in [UnitFormation.Anchor.RIGHT, UnitFormation.Anchor.LEFT]:
			if _barred(unit, taken, flank, wide * 0.5, pitch) and not _barred(unit, taken, -flank, wide - now, pitch):
				return flank
	return held_flank


## Whether any of `taken` lies on the ground from the middle of `unit` out to `reach` on the side of `flank`, as deep as
## its ranks stand in open order.
static func _barred(unit: Unit, taken: Array[KeepOffBox], flank: int, reach: float, pitch: float) -> bool:
	var front: Vector2 = unit.facing.normalized()
	var out: Vector2 = SoldierFollow.right_of(front) * reach * flank
	var half: float = NarrowWay.extents(unit, 0).y
	var head: Vector2 = unit.position + front * half
	var tail: Vector2 = head - front * (2.0 * half * pitch / unit.file_pitch_wu())
	var ground := PackedVector2Array([head, head + out, tail + out, tail])
	return taken.any(func(box: KeepOffBox) -> bool: return box.overlaps(ground))
