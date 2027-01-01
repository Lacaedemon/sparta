class_name WidensAtMark
extends RefCounted
## When a unit ordered off to form up on a wider front takes that front. Told to where it stands, it opens
## out there, as its men do so quickest at rest, if the ground beside it is free. Where rock or a friend is
## on that ground, its men would only press in among his, and neither could form: so it marches off on the
## front it has, and widens at its mark, where the line it was ordered into leaves it the ground. No drill
## book found says what a block did that was ordered wider than its place in the line: this is the sim's
## own reading.


## Give `unit`, ordered to form up facing `face`, a front of `files`: now, or at its mark (Unit.front_at_mark).
static func order(unit: Unit, files: int, face: Vector2) -> void:
	unit.front_at_mark = 0
	if files > UnitFormation.frontage(unit) and not has_room(unit, files, face):
		unit.front_at_mark = files
	else:
		unit.set_frontage(files)


## `unit` has come to its mark: it takes the front it was ordered, if it has not yet.
static func arrived(unit: Unit) -> void:
	var files: int = unit.front_at_mark
	if files > 0:
		unit.set_frontage(files)
		unit.front_at_mark = files   # his men form on it now (forming)


## Whether the men of `unit` are walking to their places on the front it takes at its mark: they go as those
## do who widen in the halt before a march, straight to them (OnHisWay).
static func forming(unit: Unit) -> bool:
	return unit.front_at_mark > 0 and unit.front_at_mark == UnitFormation.frontage(unit) \
			and unit.state == Unit.State.IDLE and not unit.has_move_target and not unit._couple_transit.is_empty()


## Whether `unit` could stand on a front of `files`, facing `face`, where it is now, clear of rock and of
## its friends as they stand, and as they will on a front they have just been given.
static func has_room(unit: Unit, files: int, face: Vector2) -> bool:
	var wide: PackedVector2Array = outline(unit.position, half(unit, files), face.angle() + PI * 0.5)
	for box: KeepOffBox in GroundTaken.by(unit, unit.file_pitch_wu()):
		if box.overlaps(wide):
			return false
	for f: Unit in FriendsGround.standing(unit, true) + FriendsMarching.near(unit):
		var theirs: Vector2 = half(f, f.formation_files(f.soldiers)) \
				+ Vector2.ONE * maxf(unit.file_pitch_wu(), f.file_pitch_wu())
		if not Geometry2D.intersect_polygons(wide,
				outline(f.position, theirs, f.soldier_block_world_angle())).is_empty():
			return false
	return true


## Half the front and half the depth of `unit`'s places on a front of `files`.
static func half(unit: Unit, files: int) -> Vector2:
	var ranks: int = UnitFormation.ranks_for(unit.soldiers, files)
	return Vector2((files - 1) * unit.file_pitch_wu(), (ranks - 1) * unit.rank_pitch_wu()) * 0.5


## The corners of a block of half-extents `extents` about `middle`, its grid turned by `angle`.
static func outline(middle: Vector2, extents: Vector2, angle: float) -> PackedVector2Array:
	return Transform2D(angle, middle) * PackedVector2Array([-extents, Vector2(extents.x, -extents.y),
			extents, Vector2(-extents.x, extents.y)])
