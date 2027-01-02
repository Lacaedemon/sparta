class_name FordTurn
extends RefCounted
## Whose turn it is at a ford two friendly blocks make for. They cross in turn, as Xenophon's companies did at a
## bridge (Anabasis 3.4.23): one keeps clear of the rear of another it follows, and of two from either bank the
## farther waits, with room for the other to come out. No source tells how two met: that is the sim's own reading.


## The ford that what is left of the way of `unit`, on its march, leads over (River.crossings); empty with none.
static func ahead(unit: Unit) -> Dictionary:
	var at: Vector2 = unit.position
	var points: PackedVector2Array = unit._kept_way.get("points", PackedVector2Array())
	if PathField.for_unit(unit) == null:
		return {}
	for to: Vector2 in points if not points.is_empty() else PackedVector2Array([unit.move_target]):
		for c in PathField.for_unit(unit).crossings:
			if PathField.segment_intersects_rect(at, to, c["ford"]):
				return c
		at = to
	return {}


## Whether friend `f` makes for the ground of `ford`: a horseman's may differ in where the deep begins, and be the same.
static func _makes_for(f: Unit, ford: Dictionary) -> bool:
	return ahead(f).get("ford", Rect2()).intersects(ford["ford"])


## Whether a man of `f` is in `ford`. Only one near it can have any there.
static func _is_in(f: Unit, ford: Dictionary) -> bool:
	return _off(f, ford) <= 2.0 * _reach(f) and FordPassage.stands_in(f, ford)


## Whether `f`, if he goes over `ford`, goes the other way from a block bound for `to`.
static func _against(f: Unit, to: Vector2, ford: Dictionary) -> bool:
	var middle: Vector2 = ford["ford"].get_center()
	return (to - middle).dot(ford["far"] - middle) * (f.move_target - middle).dot(ford["far"] - middle) < 0.0


static func _off(unit: Unit, ford: Dictionary) -> float:
	return PathField._distance_to_rect(unit.position, ford["ford"])


## The half-extents of `unit` on the front it goes over on, or has gone over on while its files come up again.
static func _half(unit: Unit) -> Vector2:
	var files: int = unit._coming_up_from if unit._coming_up_from > 0 else unit._kept_way.get("files", 0)
	return NarrowWay.extents(unit, files) if files > 0 else unit._far_tier_half_extents()


static func _reach(unit: Unit) -> float:
	return _half(unit).length()


## How far beyond its middle `f` reaches as it turns onto its next leg: its corners go round its middle, or,
## where its men keep on each other, the whole front round the leader of a flank file (GuideWheel).
static func _swing(f: Unit) -> float:
	var half: Vector2 = _half(f)
	return maxf(half.length(), half.y + 2.0 * half.x) + GapTurns.SPARE * f.soldier_body_radius() \
			if f.can_keep_relationally() else half.length()


## Whether `f` is bound farther than where `unit` stands, and so has to go round it.
static func _goes_past(f: Unit, unit: Unit) -> bool:
	return unit.position.distance_to(f.move_target) > _reach(f) + _reach(unit)


## How far from the water `unit` waits for `f`, who comes out against it: far enough for him to turn there and go
## round it, and a file's width over, since it does not step back for less (standing_back). One bound for where it
## stands goes round nobody.
static func _room(f: Unit, unit: Unit) -> float:
	var both: float = _reach(f) + _reach(unit)
	var swing: float = _swing(f) - _reach(f) if _goes_past(f, unit) else 0.0
	return both + swing + f.corner_clearance(NarrowWay.extents(f, 0)) + unit.file_pitch_wu()


## Whether `f` makes for `ford` or is in it, or, going `against` one who waits, has yet to leave the bank he comes to.
static func _goes_over(f: Unit, ford: Dictionary, against: bool) -> bool:
	return _makes_for(f, ford) or (_off(f, ford) <= 2.0 * _reach(f) if against else _is_in(f, ford))


static func _friends_on_the_march(units: Array, unit: Unit) -> Array:
	return units.filter(func(f: Unit) -> bool:
			return f != unit and f.team == unit.team and f.has_move_target and not f._waits_for_mark and f.tier != FormationTier.FAR)


## Those of `units` who come over against `unit`, or wait for it: no ground to go round till it is out with room to turn.
## One who gives way to it stands. Once it is on its way round one, he stays in the way it keeps: forgetting him as it
## backs off to turn would send it back over.
static func coming_against(units: Array, unit: Unit, to: Vector2) -> Array:
	var next: Dictionary = ahead(unit)
	var fords: Array = PathField.for_unit(unit).crossings.filter(func(c: Dictionary) -> bool: return c == next or _off(unit, c) <= _reach(unit))
	var round_whom: Array = unit._kept_way.get("friends", []) if unit._kept_way.get("round", false) else []
	return _friends_on_the_march(units, unit).filter(func(f: Unit) -> bool:
			return not round_whom.has(f.uid) and f._gives_way_to != unit.uid and fords.any(func(c: Dictionary) -> bool:
					return _against(f, to, c) and (f._held_up_by == unit.uid or _goes_over(f, c, true))))


## Whether `f` has come over the ford `unit` makes for, against it, and stands before that yet: he goes on first, or
## `unit` would find no way to the ford but another one. Once he is out to one side the way there is open.
static func has_come_over(f: Unit, unit: Unit) -> bool:
	var ford: Dictionary = ahead(unit)
	if ford.is_empty() or not _against(f, unit.move_target, ford) or _makes_for(f, ford):
		return false
	var on_way: Vector2 = Geometry2D.get_closest_point_to_segment(f.position, unit.position, ford[_own_side(unit, ford)])
	return f.position.distance_to(on_way) < _reach(f)


## Whether `f` stands on the ground the front of `unit` sweeps on its way up to `ford`, and `unit` no more than its own
## reach beyond where it waits for him: going up to him, it would halt in his way. From farther off he is gone before
## it comes.
static func _on_its_way(f: Unit, unit: Unit, ford: Dictionary) -> bool:
	if _off(unit, ford) > _room(f, unit) + _reach(unit):
		return false
	var to: Vector2 = ford[_own_side(unit, ford)]
	var side: Vector2 = unit.position.direction_to(to).orthogonal() \
			* (GuideFlank.along(unit, NarrowWay.extents(unit, 0)).x + unit.soldier_body_radius())
	var ground := Rect2(-_half(f), 2.0 * _half(f)).grow(f.soldier_body_radius())
	var here: Vector2 = unit.position - f.position
	var there: Vector2 = to - f.position
	return KeepOffBox.new(ground, f.soldier_block_world_angle()).overlaps(
			PackedVector2Array([here - side, here + side, there + side, there - side]))


## Whether `f`, nearer `ford` than `unit`, is to come by `unit` from there, and stands in its way to it yet.
static func _comes_past(f: Unit, unit: Unit, to: Vector2, ford: Dictionary) -> bool:
	return _against(f, to, ford) and _off(f, ford) < _off(unit, ford) and _goes_past(f, unit) \
			and (unit.position.distance_to(f.position) < _reach(f) + _reach(unit) or _on_its_way(f, unit, ford))


## Whether `f` gives way to `unit`, or is to go over a ford behind it as `unit` over one behind `f`, each in the other's
## way: were each to wait for the other, neither would go. They settle it as any two who meet (GivesWay).
static func _settled_between(f: Unit, unit: Unit) -> bool:
	var ford: Dictionary = ahead(f) if not FordPassage.water(f).is_empty() else {}
	return f._gives_way_to == unit.uid or not ford.is_empty() and _comes_past(unit, f, f.move_target, ford)


## The friend for whom `unit`, on its way to `to`, waits its turn at a ford: one bound the other way, till he
## is out and past it, off the ground its front is to sweep (or, bound for where it stands, till it has room to go),
## or one before it not yet clear of its front. It leaves the first `more` room than it needs to stand where it does.
static func waits_for(unit: Unit, to: Vector2, more: float = 0.0) -> Unit:
	var ford: Dictionary = ahead(unit) if not FordPassage.water(unit).is_empty() else {}
	if ford.is_empty() or _is_in(unit, ford):
		return null
	var off: float = _off(unit, ford)
	for f: Unit in _friends_on_the_march(unit.get_tree().get_nodes_in_group("units"), unit):
		var against: bool = _against(f, to, ford)
		var near: bool = unit.position.distance_to(f.position) < _reach(f) + _reach(unit)
		var passes: bool = _comes_past(f, unit, to, ford) and not f.is_engaged() and not _settled_between(f, unit)
		var goes: bool = (_room(f, unit) + more > off if against else near) and _goes_over(f, ford, against)
		var theirs: float = _off(f, ford) if _makes_for(f, ford) and not _is_in(f, ford) else -1.0
		if (passes or goes) and (theirs < off or theirs == off and f.uid < unit.uid):
			return f
	return null


## Whether `unit`, on its way to `to`, waits its turn at a ford or stands no farther off from where it would than it
## needs to turn round in: it has stepped back to give room (leg_back), or been borne back in a fight.
static func stands_by(unit: Unit, to: Vector2) -> bool:
	return waits_for(unit, to, unit.corner_clearance(NarrowWay.extents(unit, 0))) != null


## How `unit`, halted on its way to `to`, goes: it stands, but where it waits for `f` too near the ford for him to come
## out, it steps back from the water till there is room, or as far as the field, rock and standing friends let it.
static func standing_back(unit: Unit, to: Vector2, f: Unit) -> Vector2:
	var back: Vector2 = _back(unit, to, f)
	if back == Vector2.ZERO or not _clear_behind(unit, back, unit.file_pitch_wu()):
		return Vector2.ZERO
	return back * minf(unit.walk_speed, unit.jog_speed * unit.back_speed_fraction)


## Where the middle of `unit`, whose men keep on each other, goes to give the friend it waits for room to come out
## (standing_back), or INF where it stands: its guide leads it there at one word.
static func leg_back(unit: Unit) -> Vector2:
	var f: Unit = waits_for(unit, unit.move_target)
	var back: Vector2 = _back(unit, unit.move_target, f)
	var step: float = unit.file_pitch_wu()
	var steps: int = 0
	while back != Vector2.ZERO and steps * step < _room(f, unit) - _off(unit, ahead(unit)) \
			and _clear_behind(unit, back, (steps + 1) * step):
		steps += 1
	return unit.position + back * steps * step if steps > 0 else Vector2.INF


## Whether the leg `unit`'s guide is on leads away from the ford it waits its turn at.
static func on_leg_back(unit: Unit) -> bool:
	var ford: Rect2 = ahead(unit)["ford"]
	var at: Vector2 = GuideWay.middle(unit)
	return PathField._distance_to_rect(GuideWay.mark(unit), ford) > PathField._distance_to_rect(at, ford) \
			and not PathField.segment_intersects_rect(at, GuideWay.mark(unit), ford)


## Which way `unit` steps back from the ford where it waits for `f`, or zero where it has no call to: one who
## goes past it has, once he is out, the room he was left.
static func _back(unit: Unit, to: Vector2, f: Unit) -> Vector2:
	var ford: Dictionary = ahead(unit)
	if f == null or _goes_past(f, unit) and not _goes_over(f, ford, false) or not _against(f, to, ford) or unit._in_enemy_contact or unit.is_engaged() \
			or _room(f, unit) - _off(unit, ford) <= unit.file_pitch_wu():
		return Vector2.ZERO
	return ford["ford"].get_center().direction_to(ford[_own_side(unit, ford)])


## The end of `ford` that lies on the bank `unit` is on: the key to it.
static func _own_side(unit: Unit, ford: Dictionary) -> String:
	return "near" if unit.position.distance_to(ford["near"]) < unit.position.distance_to(ford["far"]) else "far"


## Whether the ground is open for `unit` to step back `far` along `back`.
static func _clear_behind(unit: Unit, back: Vector2, far: float) -> bool:
	var half: Vector2 = NarrowWay.extents(unit, 0)
	var files: Vector2 = Vector2.from_angle(unit.soldier_block_world_angle())
	var side: Vector2 = back.orthogonal() * (half.x * absf(files.cross(back)) + half.y * absf(files.dot(back)))
	var rear: Vector2 = unit.position + back * (half.x * absf(files.dot(back)) + half.y * absf(files.cross(back)) + far)
	var behind := PackedVector2Array([unit.position - side, unit.position + side, rear + side, rear - side])
	return unit.field_bounds.has_point(rear) \
			and not WaysPast.ground_about(unit).any(func(b: KeepOffBox) -> bool: return b.overlaps(behind))
