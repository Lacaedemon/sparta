class_name NarrowWay
extends RefCounted
## Which front the guide of a marching block goes past standing friends on (MarchRoundFriends): its own, or
## a narrower one, with its outer files fallen back (FilesFallBack), where that opens a way so much
## shorter that it is worth the drill. The drill costs the ground the block grows deeper by, once as
## the files fall back and once as they come up: the sim's own reading, as no source weighs the two.


## The fronts `unit` could go on, in files, the widest first: the one it is on, and each its outer files
## leave it by falling back, down to Unit.least_gap_files.
static func fronts(unit: Unit) -> PackedInt32Array:
	var out := PackedInt32Array([unit.formation_files(unit.soldiers)])
	while FilesFallBack.can(unit) and out[-1] > 1 \
			and FilesFallBack.middle(out[-1]) >= maxi(1, unit.least_gap_files):
		out.append(FilesFallBack.middle(out[-1]))
	return out


## The half-extents of `unit` on a front of `files`: as it stands, or as it stands once its files have
## fallen back that far, each time as deep again.
static func extents(unit: Unit, files: int) -> Vector2:
	var widest: int = unit.formation_files(unit.soldiers) if unit._fronts_before.is_empty() \
			else unit._fronts_before[0]
	if files <= 0 or files == widest:
		return unit._formation_local_half_extents()
	var ranks: int = UnitFormation.ranks_for(unit.soldiers, widest)
	while widest > files:
		widest = FilesFallBack.middle(widest)
		ranks *= 2
	return Vector2((files - 1) * unit.file_pitch_wu(), (ranks - 1) * unit.rank_pitch_wu()) * 0.5


## How far short of its mark the centre of `unit` halts with its files still fallen back, so that it stands
## on the mark once they have come up beside its front rank.
static func shy(unit: Unit) -> float:
	return 0.0 if unit._fronts_before.is_empty() \
			else extents(unit, unit.formation_files(unit.soldiers)).y - extents(unit, unit._fronts_before[0]).y


## Whether `unit` is on its way through a gap on a narrower front, or making for one.
static func passing(unit: Unit) -> bool:
	return not unit._fronts_before.is_empty() or unit._kept_way.get("files", 0) > 0


## The way worth taking of those found for each front: `look` gives the way for a number of files
## (KeptWay.look, "points" empty where there is none). With "files", its front, 0 for the one it is on.
static func best(unit: Unit, look: Callable) -> Dictionary:
	var out: Dictionary = {}
	var least: float = INF
	var deep: float = 0.0
	for files in fronts(unit):
		var found: Dictionary = look.call(files)
		var half: float = extents(unit, files).y
		if out.is_empty():
			out = found.merged({"files": 0}, true)   # its own front, where no other is worth it
			deep = half
		var points: PackedVector2Array = found["points"]
		var cost: float = 4.0 * (half - deep) if not points.is_empty() else INF
		var at: Vector2 = unit.position
		for p in points:
			cost += at.distance_to(p)
			at = p
		if cost < least:
			least = cost
			out = found.merged({"files": files if half > deep else 0}, true)
	return out


## How far along the way through `points` the friends and the rock (`boxes`) first leave the block's
## centre less than `room` either side, looking from `behind` it to `ahead`; INF where they do not.
static func tight_at(unit: Unit, points: PackedVector2Array, boxes: Array[KeepOffBox], room: float,
		behind: float, ahead: float) -> float:
	var step: float = unit.file_pitch_wu()
	var at: Vector2 = unit.position - unit.facing * behind
	var gone: float = -behind
	for to: Vector2 in PackedVector2Array([unit.position]) + points:
		var leg: float = at.distance_to(to)
		var on: float = 0.0
		while on < leg and gone + on <= ahead:
			var p: Vector2 = at.move_toward(to, on)
			if boxes.any(func(b: KeepOffBox) -> bool: return b.crowds(p, room)):
				return gone + on
			on += step
		gone += leg
		at = to
	return INF
