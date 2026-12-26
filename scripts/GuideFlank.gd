class_name GuideFlank
extends RefCounted
## A block whose men keep on each other marches by the flank, or to its rear, where it keeps its front
## though its way lies off it: it has no room to wheel (WheelRoom), or not far enough to go to be worth a
## wheel. At the word each man turns in his place to the spear or the shield side, or about, whichever of the
## block's faces looks nearest the way, and they walk off as they stand, each still keeping on the same men.
## They turn to their front again where that leg ends, or once there is room to wheel. A slant of less than
## half a right angle they march aslant, their front kept, and a couple of steps they sidestep.
##
## Asclepiodotus (Tactics 10) names these turns, made by each man where he stands. When a leader would call
## for one rather than a slant is the sim's own reading.


## `unit`'s guide keeps the front on the leg he takes up, which goes by `way`: he settles how far the men
## turn off it (Unit.guide_aside), once a leg.
static func take_up(unit: Unit, way: Vector2) -> void:
	var mark: Vector2 = GuideWay.mark(unit)
	if unit.guide_aside_mark == mark:
		return
	unit.guide_aside_mark = mark
	unit.guide_aside = 0.0 if way.length() <= unit.guide_sidesteps \
			else roundi(unit.facing.angle_to(way) / (PI * 0.5)) * PI * 0.5


## How far `unit`'s men are to be turned off their front now: none, once the march is over.
static func _wanted(unit: Unit) -> float:
	return unit.guide_aside if unit.marches_on_guide() else 0.0


## Whether they are turning still. The guide stands until they have.
static func turning(unit: Unit) -> bool:
	return unit._turned_aside != _wanted(unit)


## Which way each of `unit`'s first `n` men looks this tick: the front his place in the block gives him
## (GuideWheel.facings), and so far off it as he has turned, all at one word. Men on the move halt first,
## unless the block is sent off some other way than behind its guide. In a fight each looks to his front.
static func faces(unit: Unit, n: int, delta: float) -> PackedVector2Array:
	var keeps: bool = unit.keeps_relationally(n)
	var out: PackedVector2Array = GuideWheel.facings(unit, n) if keeps and unit.guide_wheels \
			else unit.soldier_world_facings(n)
	if unit.state == Unit.State.FIGHTING:
		unit._turned_aside = 0.0
	elif turning(unit) and (not keeps and unit.has_move_target or GuideWay.come_up(unit)):
		unit._turned_aside = move_toward(unit._turned_aside, _wanted(unit), Unit.TURN_RATE * delta)
	return _turned(out, unit._turned_aside)


## The front each of `unit`'s men has in the block, however he is turned off it.
static func fronts(unit: Unit) -> PackedVector2Array:
	return _turned(unit._sim_soldier_facing, -unit._turned_aside)


static func _turned(looks: PackedVector2Array, by: float) -> PackedVector2Array:
	return looks if by == 0.0 else Transform2D(by, Vector2.ZERO) * looks
