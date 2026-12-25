class_name GroupMarksApart
extends RefCounted
## The marks of units ordered off together (GroupMark), no two of them the same ground. A block that
## turns to march stands longer that way than it did in line, so blocks that stood clear of each other
## would come to stand among each other's men. Of two such, the one behind halts short of the one ahead.
## Two who march beside each other keep their places in the line: neither is in the other's way.
## A leg queued behind others is not looked at: where each will set off from, and which way it will
## stand then, is not known yet, so its marks keep the line's shape and each unit halts short of friends
## it finds there (MarchRoundFriends).

## How often a mark is looked at again, once it is drawn back from one unit's ground, for the others'.
const LOOKS := 4   # a search bound, not a gameplay length


## The mark of each of `units` by uid, when their middle (`centre`) is ordered to `dest`.
static func marks(units: Array[Unit], centre: Vector2, dest: Vector2, looks: int = LOOKS) -> Dictionary:
	var way: Vector2 = dest - centre
	var from_front: Array[Unit] = units.duplicate()
	from_front.sort_custom(func(a: Unit, b: Unit) -> bool:
		var by: float = (a.position - b.position).dot(way)
		return by > 0.0 or by == 0.0 and a.uid < b.uid)
	var out := {}
	var halts := {}   # where each will come to stand: rock may hold it short of its mark
	var ahead: Array[Unit] = []
	for u in from_front:
		var mark: Vector2 = dest + (u.position - centre)
		var halt: Vector2 = halt_at(u, mark)
		for _look in looks:
			var was: Vector2 = halt
			for f in ahead:
				if follows(f.position - u.position, way):
					halt = short_of(u, halt, f, halts[f.uid])
			if halt == was:
				break
			halt = halt_at(u, halt)
			mark = halt
		out[u.uid] = mark
		halts[u.uid] = halt
		ahead.append(u)
	return out


## Where rock or the field's edge has `u` halt on its way to `mark`, standing there as it will come to
## stand (Unit.ranks_on_arrival). Before it has turned to march it does not stand that way yet, so
## Unit.clamp_order_destination would have it halt too near the rock.
static func halt_at(u: Unit, mark: Vector2) -> Vector2:
	var stands: Dictionary = u._order_clamp_context(mark)
	return OrderFootprint.clamp_destination(stands["field"], u.position, mark,
			Vector2.from_angle(u.ranks_on_arrival(mark, false)), stands["half"], u.order_clear_step,
			u.order_clear_tolerance, stands["bounds"])


## Whether a unit that has another `to_it` from it, both marching `way`, has it ahead more than beside.
static func follows(to_it: Vector2, way: Vector2) -> bool:
	return to_it.dot(way) > absf(to_it.cross(way))


## `mark`, or where `u` halts on the way there short of the ground `f` is to hold at `theirs`, if the two
## would share ground. Two who share some as they stand are let be: no mark on the way parts them.
static func short_of(u: Unit, mark: Vector2, f: Unit, theirs: Vector2) -> Vector2:
	var a: float = f.ranks_on_arrival(theirs, false)
	var b: float = u.ranks_on_arrival(mark, false)
	if shared(u, mark, b, f, theirs, a) <= OrderFootprint.AREA_SLACK or shared(u, u.position,
			u.soldier_block_world_angle(), f, f.position, f.soldier_block_world_angle()) > 0.0:
		return mark
	return OrderFootprint.clamp_destination(_ground(f), (u.position - theirs).rotated(-a),
			(mark - theirs).rotated(-a), Vector2.from_angle(b - a),
			_half(u) + Vector2.ONE * (u.soldier_body_radius() + f.soldier_body_radius())).rotated(a) + theirs


## The ground, in square wu, that `u` at `at` and `f` at `theirs` share, their ranks along `b` and `a`.
static func shared(u: Unit, at: Vector2, b: float, f: Unit, theirs: Vector2, a: float) -> float:
	return _ground(f).footprint_overlap_area((at - theirs).rotated(-a), Vector2.from_angle(b - a), _half(u))


static func _ground(f: Unit) -> PathField:
	var held := PathField.new(Rect2())
	held.block_rect(Rect2(-_half(f), 2.0 * _half(f)))
	return held


## Half the ground `u`'s places take up, along its ranks and its files.
static func _half(u: Unit) -> Vector2:
	return u._far_tier_half_extents() if u.tier == FormationTier.FAR else u._formation_local_half_extents()
