class_name WayOffFoes
extends RefCounted
## The way back for riders on cycle charge who fought one foe and now have another nearest
## (Unit._cycle_back_clear_of): toward no foe whose men stand in reach of theirs.

## A lead on a bearing no greater than this is rounding, not a way toward the man.
const EPS := 0.000001


## The bearings a rider reads as he looks round for his way out: to the nearest man of `enemy`, of the
## foe of uid `last_uid`, whom the riders fought before him, while he lives, and of every other formed
## foe with a man in reach of one of theirs.
static func bearings(unit: Unit, enemy: Unit, last_uid: int) -> Array[Vector2]:
	var foes: Array[Unit] = [enemy]
	var last: Unit = unit._live_foe_by_uid(last_uid)
	if last != null and last != enemy:
		foes.append(last)
	if unit.is_inside_tree():
		for node in unit.get_tree().get_nodes_in_group("units"):
			var foe: Unit = node as Unit
			if foe != null and foe.team != unit.team and foe.state != Unit.State.DEAD \
					and not foes.has(foe) and unit.meets_formed_men(foe):
				foes.append(foe)
	var out: Array[Vector2] = []
	for foe in foes:
		var toward: Vector2 = unit._toward_nearest_man(foe)
		if toward != Vector2.ZERO:
			out.append(toward)
	return out


## The way nearest `way` that leads toward none of `toward` (unit vectors): `way` itself where it does
## that already, else square to one of them. Of two ways as near, the one to the left of the first
## bearing. Where the men stand all round and every way leads toward one of them, the way out through
## the widest gap between two. A unit vector, or ZERO for a ZERO `way`.
static func clear_of(way: Vector2, toward: Array[Vector2]) -> Vector2:
	way = way.normalized()
	if way == Vector2.ZERO or _lead(way, toward) <= EPS:
		return way
	var best := Vector2.ZERO
	for bearing in toward:
		for square: Vector2 in [bearing.orthogonal(), -bearing.orthogonal()]:
			if _lead(square, toward) <= EPS \
					and (best == Vector2.ZERO or square.dot(way) > best.dot(way) + EPS):
				best = square
	return best if best != Vector2.ZERO else _widest_gap(way, toward)


## How far `way` leads toward whichever of `toward` it leads toward most: 1 straight at a man, 0 square
## to him.
static func _lead(way: Vector2, toward: Array[Vector2]) -> float:
	var most := -1.0
	for bearing in toward:
		most = maxf(most, way.dot(bearing))
	return most


## The middle of the widest gap between two of `toward`; of gaps as wide, the one nearer `way`.
static func _widest_gap(way: Vector2, toward: Array[Vector2]) -> Vector2:
	var best: Vector2 = way
	for i in range(toward.size()):
		for j in range(i):
			var middle: Vector2 = (toward[i] + toward[j]).normalized()
			for out: Vector2 in [middle, -middle]:
				var gain: float = _lead(best, toward) - _lead(out, toward)
				if out != Vector2.ZERO and (gain > EPS or (gain > -EPS and out.dot(way) > best.dot(way))):
					best = out
	return best
