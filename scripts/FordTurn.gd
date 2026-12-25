class_name FordTurn
extends RefCounted
## Whose turn it is at a ford two friendly blocks make for. They cross in turn, as Xenophon's companies did at
## a bridge (Anabasis 3.4.23): one that follows another over keeps clear of its rear, and of two that come from
## either bank the one farther from the ford waits on its own, with room before it for the other to come out.
## No source tells how two friendly blocks met at a ford: that is the sim's own reading.


## The ford that what is left of the way of `unit`, on its march, leads over (River.crossings); empty with none.
static func ahead(unit: Unit) -> Dictionary:
	var at: Vector2 = unit.position
	var points: PackedVector2Array = unit._kept_way.get("points", PackedVector2Array())
	for to: Vector2 in points if not points.is_empty() else PackedVector2Array([unit.move_target]):
		for c in PathField.for_unit(unit).crossings:
			if PathField.segment_intersects_rect(at, to, c["ford"]):
				return c
		at = to
	return {}


## Whether friend `f` makes for the ground `ford` lies on: a ford of horsemen and one of men on foot may differ in
## where the deep begins, and still be one ford.
static func _makes_for(f: Unit, ford: Dictionary) -> bool:
	return ahead(f).get("ford", Rect2()).intersects(ford["ford"])


## Whether a man of `f` is in `ford`. Only one near it can have any there.
static func _is_in(f: Unit, ford: Dictionary) -> bool:
	return _off(f, ford) <= 2.0 * _reach(f) and FordPassage.stands_in(f, ford)


## Whether `f`, if he goes over `ford`, goes the other way from a block bound for `to`.
static func _against(f: Unit, to: Vector2, ford: Dictionary) -> bool:
	var over: Vector2 = ford["far"] - ford["near"]
	var middle: Vector2 = ford["ford"].get_center()
	return (to - middle).dot(over) * (f.move_target - middle).dot(over) < 0.0


static func _off(unit: Unit, ford: Dictionary) -> float:
	return PathField._distance_to_rect(unit.position, ford["ford"])


## Half the diagonal of `unit` on the front it goes over on, or has gone over on while its files come up again.
static func _reach(unit: Unit) -> float:
	var files: int = unit._coming_up_from if unit._coming_up_from > 0 else unit._kept_way.get("files", 0)
	return (NarrowWay.extents(unit, files) if files > 0 else unit._far_tier_half_extents()).length()


## Whether `f` is on his march over `ford`, in it or making for it, and has yet to leave the bank he comes to if he
## goes `against` a block that waits there.
static func _goes_over(f: Unit, ford: Dictionary, against: bool) -> bool:
	return _makes_for(f, ford) or (_off(f, ford) <= 2.0 * _reach(f) if against else _is_in(f, ford))


static func _friends_on_the_march(units: Array, unit: Unit) -> Array:
	return units.filter(func(f: Unit) -> bool:
			return f != unit and f.team == unit.team and f.has_move_target and f.tier != FormationTier.FAR)


## Those of `units` who come over against `unit`, on its way to `to`, and do not wait for it: one of them who
## stands a moment, to drill, is no ground to go round.
static func coming_against(units: Array, unit: Unit, to: Vector2) -> Array:
	var ford: Dictionary = ahead(unit)
	return [] if ford.is_empty() else _friends_on_the_march(units, unit).filter(func(f: Unit) -> bool:
			return f._held_up_by != unit.uid and _against(f, to, ford) and _goes_over(f, ford, true))


## Whether `unit`, on its march, stands waiting its turn (waits_for): it notes for whom.
static func waits(unit: Unit) -> bool:
	var f: Unit = waits_for(unit, unit.move_target)
	unit._held_up_by = f.uid if f != null else unit._held_up_by
	return f != null


## The friend for whom `unit`, on its way to `to`, waits its turn at a ford: one who comes over the other way, or
## who goes over before it and is not yet clear of its front; null where it waits for none.
static func waits_for(unit: Unit, to: Vector2) -> Unit:
	var ford: Dictionary = ahead(unit) if not FordPassage.water(unit).is_empty() else {}
	if ford.is_empty() or _is_in(unit, ford):
		return null
	var off: float = _off(unit, ford)
	for f: Unit in _friends_on_the_march(unit.get_tree().get_nodes_in_group("units"), unit):
		var against: bool = _against(f, to, ford)
		var room: float = 2.0 * _reach(f) + _reach(unit) - off if against \
				else _reach(f) + _reach(unit) - unit.position.distance_to(f.position)
		if room <= 0.0 or not _goes_over(f, ford, against):
			continue
		var theirs: float = _off(f, ford) if _makes_for(f, ford) and not _is_in(f, ford) else -1.0
		if theirs < off or theirs == off and f.uid < unit.uid:
			return f
	return null
