class_name GuideFlank
extends RefCounted
## A block whose men keep on each other marches by the flank, or to its rear, where it keeps its front
## though its way lies off it: it has no room to wheel (WheelRoom), or not far enough to go to be worth a
## wheel. At the word each man turns in his place to the spear or the shield side, or about, whichever of the
## block's faces looks nearest the way, and they walk off as they stand, each still keeping on the same men, but
## turned about on the man now before him (about).
## They turn to their front again where that leg ends, or once there is room to wheel. A slant of less than
## half a right angle they march aslant, their front kept, and a couple of steps they sidestep.
## Men whom a drill turned so before they were sent on go off the same way (goes_as_turned).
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
	unit.guide_aside = 0.0 if way.length() <= unit.guide_sidesteps and not _too_close_to_back(unit, way) \
			else roundi(unit.facing.angle_to(way) / (PI * 0.5)) * PI * 0.5


## Whether a block of extents `half` and bodies `body` gets from `from` to `to` clear of `boxes` with its front
## kept to `front`: what its front and its depth sweep on the way touches none.
static func is_open(boxes: Array[KeepOffBox], from: Vector2, to: Vector2, front: Vector2, half: Vector2, body: float) -> bool:
	var ahead: Vector2 = front * (half.y + body)
	var aside: Vector2 = front.orthogonal() * (half.x + body)
	var block := PackedVector2Array([ahead + aside, ahead - aside, -ahead - aside, aside - ahead])
	var swept: PackedVector2Array = Geometry2D.convex_hull(Transform2D(0.0, from) * block + Transform2D(0.0, to) * block)
	return not boxes.any(func(b: KeepOffBox) -> bool: return b.overlaps(swept.slice(0, -1)))


## Where on or beyond the end of the first of two `legs` (three points) such a block goes off along the second
## with its front kept and its last men clear of `boxes`, or INF.
static func past(boxes: Array[KeepOffBox], legs: Array[Vector2], front: Vector2, half: Vector2, body: float) -> Vector2:
	var on: Vector2 = legs[0].direction_to(legs[1]) * GapTurns.STEP
	for k in range(ceili(4.0 * half.length() / GapTurns.STEP) + 1):
		if is_open(boxes, legs[1] + on * k, legs[2], front, half, body):
			return legs[1] + on * k if is_open(boxes, legs[1], legs[1] + on * k, front, half, body) else Vector2.INF
	return Vector2.INF


## Whether `unit`'s men, for a way that goes to their rear, stand in ranks too close to step back in: each has the man
## behind him against his back.
static func _too_close_to_back(unit: Unit, way: Vector2) -> bool:
	return absf(unit.facing.angle_to(way)) > PI * 0.75 and unit.rank_pitch_wu() <= 2.0 * unit.soldier_body_radius()


## Whether `unit`'s men go with their backs to the front the block was drawn up on, having turned about on this march
## or before it (goes_as_turned): each then keeps on the man behind him in the ranks, whom he sees before him now,
## and the rear man of the guide's file leads.
static func about(unit: Unit) -> bool:
	var before: float = unit.grid_fold() if goes_as_turned(unit) else 0.0
	return cos(before + unit._turned_aside) < 1e-6 - 1.0


## Whether such a block has to wheel onto a slant leg too short to be worth it otherwise (GuideWheel), as it
## does not get by with its front kept: one at least as long as its front is wide.
static func must_wheel(boxes: Array[KeepOffBox], from: Vector2, to: Vector2, front: Vector2, half: Vector2, body: float) -> bool:
	return absf(front.angle_to(to - from)) < PI * 0.25 and from.distance_to(to) > 2.0 * half.x \
			and not is_open(boxes, from, to, front, half, body)


## How far `unit`'s men are to be turned off their front now: none, once the march is over.
static func _wanted(unit: Unit) -> float:
	return unit.guide_aside if unit.marches_on_guide() else 0.0


## Whether they are turning still. The guide stands until they have.
static func turning(unit: Unit) -> bool:
	return unit._turned_aside != _wanted(unit)


## Which way each of `unit`'s first `n` men looks this tick: the front his place in the block gives him
## (GuideWheel.facings, or for men who stand turned the unit's own), and so far off it as he has turned, all at one word. Men on the move halt first,
## unless the block is sent off some other way than behind its guide. In a fight each looks to his front.
static func faces(unit: Unit, n: int, delta: float) -> PackedVector2Array:
	var keeps: bool = unit.keeps_relationally(n)
	var out: PackedVector2Array = GuideWheel.facings(unit, n) if keeps and unit.guide_wheels and not stands_turned(unit) \
			else unit.soldier_world_facings(n)
	if unit.state == Unit.State.FIGHTING:
		unit._turned_aside = 0.0
	elif turning(unit) and (not keeps and unit.has_move_target or GuideWay.come_up(unit)):
		unit._turned_aside = move_toward(unit._turned_aside, _wanted(unit), Unit.TURN_RATE * delta)
	return _turned(out, unit._turned_aside)


## Whether `unit`'s men stand turned in their places by a drill turn, to a flank or about, so that the front the
## block was drawn up on lies aside of them or behind (Unit.grid_fold).
static func stands_turned(unit: Unit) -> bool:
	return cos(unit.grid_fold()) < 1.0 - 1e-6


## Whether `unit`, whose men stand turned to a flank or about, goes off so on the plain march it is sent on:
## they walk off as they stand, each still keeping on the same men. So they do too on a march whose order
## turned them where they stood (Battle's rear move, FlankMarch).
static func goes_as_turned(unit: Unit) -> bool:
	var order: Order = unit.current_order
	return stands_turned(unit) and absf(sin(2.0 * unit.grid_fold())) < 1e-3 and is_zero_approx(unit._grid_lag) \
			and unit.can_keep_relationally() and not unit._formation_mirror_x and unit.state != Unit.State.FIGHTING \
			and _only_marches(order) and Unit._marching_mode(order.order_mode) \
			and unit.target_enemy == null and unit.support_target == null \
			and unit.deploy_facing == Vector2.ZERO and unit.ordered_facing == Vector2.ZERO


## Whether `order` is a march, after a halt to form ranks or a turn in place or without: no wheel, and no drill.
static func _only_marches(order: Order) -> bool:
	return order != null and order.type == Order.Type.MOVE and order.children.all(func(o: Order) -> bool:
			return o.type in [Order.Type.MOVE, Order.Type.ABOUT_FACE, Order.Type.QUARTER_TURN])


## The half-extents `half` of `unit` (across its files, along them) as they lie across the way it looks and along
## that: the other way round where its men stand turned to a flank.
static func along(unit: Unit, half: Vector2) -> Vector2:
	return Vector2(half.y, half.x) if absf(cos(unit.grid_fold())) < 1e-3 else half


## The front each of `unit`'s men has in the block, however he is turned off it. Those who stand turned by a
## drill turn still have the front they turned from: who stood before a man and beside him still does.
## With `ago`, the front they had so many seconds before, where the guide wheels them (GuideWheel) or a
## fight's turn is given back (Unit._bleed_absorbed_fold), so that each knows how his place swings round.
static func fronts(unit: Unit, ago: float = 0.0) -> PackedVector2Array:
	if stands_turned(unit):
		var out := unit._sim_soldier_facing.duplicate()
		out.fill(unit.facing.rotated(unit.grid_fold() - (GuideWheel.rate(unit) + unit._grid_lag_rate) * ago))
		return out
	return _turned(unit._sim_soldier_facing, -unit._turned_aside)


## Whether the file on the right flank, as the block was drawn up, is the one `unit` wheels on by `turn`: the one
## on the side it turns to, or, where its men stand turned to a flank, the one that goes first.
static func wheels_on_the_right(unit: Unit, turn: float) -> bool:
	var fold: float = unit.grid_fold()
	if absf(cos(fold)) < 1e-3:
		return sin(fold) < 0.0
	return (turn > 0.0) == (cos(fold) > 0.0)


## Which side of the way it looks that man stands on at such a block's head: 1 the right, -1 the left.
static func wheel_side(unit: Unit, turn: float) -> float:
	var fold: float = unit.grid_fold()
	return signf(sin(fold)) if absf(cos(fold)) < 1e-3 else signf(turn)


## Whether `unit`'s men stood turned about before they were sent on, and go so: the rear man of a file leads it.
static func goes_about(unit: Unit) -> bool:
	return cos(unit.grid_fold()) < 1e-6 - 1.0 and goes_as_turned(unit)


static func _turned(looks: PackedVector2Array, by: float) -> PackedVector2Array:
	return looks if by == 0.0 else Transform2D(by, Vector2.ZERO) * looks
