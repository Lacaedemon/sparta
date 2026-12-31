class_name PushBackFelt
extends RefCounted
## SoldierPushBack's touch: which comrades each man felt against him this tick. A man feels a comrade
## he stopped short of (his step was cut at that comrade's body, PushBackStopShort), and one whose
## body touches his once the bodies have settled. Each man's own memory, kept for the next tick
## (Unit._sim_felt), where two men who change places must each have felt the other
## (NeighboursTrade).

const Crowd = preload("res://scripts/PushBackCrowd.gd")


## Note in `c` that the men of each pair of `pairs` that `cut` marks stopped short of the other
## (cut[k]: pairs[k] of pairs[k + 1]; cut[k + 1]: the other way).
static func _stopped(c: Crowd, pairs: PackedInt32Array, cut: PackedByteArray) -> void:
	for k in range(0, pairs.size(), 2):
		for side in range(2):
			if cut[k + side] == 1:
				_note(c, pairs[k + side], pairs[k + 1 - side])


## Note in `c` that each man of the pairs of `pairs` whose bodies touch once they have settled
## (within the touching distance, give or take the roundoff in where each of the two stands,
## PushBackTouch._roundoff) felt the other.
static func _touching(c: Crowd, pairs: PackedInt32Array) -> void:
	for k in range(0, pairs.size(), 2):
		var i: int = pairs[k]
		var j: int = pairs[k + 1]
		var roundoff: float = PushBackTouch._roundoff(c, i) + PushBackTouch._roundoff(c, j)
		if c.pos[i].distance_to(c.pos[j]) <= PushBackTouch.touch(c, i, j) + roundoff:
			_note(c, i, j)
			_note(c, j, i)


## Note that man `i` of `c` felt comrade `j` of his own unit (Crowd.felt_by).
static func _note(c: Crowd, i: int, j: int) -> void:
	if c.group[i] == c.group[j] and c.down[i] == 0 and c.down[j] == 0:
		c.felt_by.append(i)
		c.felt_by.append(j)


## Each man of `bodies` (the units of `c`, in its order), the comrades of his unit he felt this tick,
## by their index in it: Unit._sim_felt; and those of them he felt held fast against him
## (Crowd.held_by): Unit._sim_held_against, with the way he felt each held (Crowd.held_way):
## Unit._sim_held_ways.
static func _scatter(bodies: Array[Unit], c: Crowd) -> void:
	var felt: Array = _lists(bodies, c, c.felt_by)
	var ways: Array = []
	var held: Array = _lists(bodies, c, c.held_by, c.held_way, ways)
	for g in range(bodies.size()):
		bodies[g]._sim_felt = felt[g]
		bodies[g]._sim_held_against = held[g]
		bodies[g]._sim_held_ways = ways[g]


## Per unit of `bodies` (the units of `c`, in its order), per man, the comrades `by` (by twos: man,
## comrade, by their index in the crowd) notes for him, by their index in his unit, each once; and
## into `way_lists`, alongside, the first of `ways` (one per pair of `by`) noted with each.
static func _lists(bodies: Array[Unit], c: Crowd, by: PackedInt32Array,
		ways := PackedVector2Array(), way_lists: Array = []) -> Array:
	var first := PackedInt32Array()   # each unit's first man in the crowd
	var lists: Array = []
	var k: int = 0
	for u in bodies:
		first.append(k)
		var n: int = u._sim_soldier_pos.size()
		var each: Array = []
		var each_way: Array = []
		for i in range(n):
			each.append(PackedInt32Array())
			each_way.append(PackedVector2Array())
		lists.append(each)
		way_lists.append(each_way)
		k += n
	for q in range(0, by.size(), 2):
		var g: int = c.group[by[q]]
		var mine: PackedInt32Array = lists[g][by[q] - first[g]]
		var him: int = by[q + 1] - first[g]
		if not mine.has(him):
			mine.append(him)
			lists[g][by[q] - first[g]] = mine
			if not ways.is_empty():
				var my_ways: PackedVector2Array = way_lists[g][by[q] - first[g]]
				my_ways.append(ways[q >> 1])
				way_lists[g][by[q] - first[g]] = my_ways
	return lists


## Close `unit`'s felt lists (Unit._sim_felt, _sim_held_against with _sim_held_ways) up over man
## `dead`, who falls (SoldierMelee.reap): his own list goes, every other man forgets him, and each
## comrade above him is renumbered one down, as every per-man array closes up over him.
static func forget(unit: Unit, dead: int) -> void:
	_close_up(unit._sim_felt, dead)
	if dead < unit._sim_held_against.size():
		if unit._sim_held_ways.size() != unit._sim_held_against.size():
			unit._sim_held_ways = []   # not alongside: no way is read off it (PushBackUnits.gather)
		_close_up(unit._sim_held_against, dead, unit._sim_held_ways)


## Close the per-man index lists `lists` up over man `dead`, as forget does, and the per-man lists
## `along` that run alongside them, if any.
static func _close_up(lists: Array, dead: int, along: Array = []) -> void:
	lists.remove_at(dead)
	if not along.is_empty():
		along.remove_at(dead)
	for m in range(lists.size()):
		var out := PackedInt32Array()
		var out_along := PackedVector2Array()
		var ids: PackedInt32Array = lists[m]
		for e in range(ids.size()):
			var j: int = ids[e]
			if j != dead:
				out.append(j - 1 if j > dead else j)
				if not along.is_empty():
					out_along.append((along[m] as PackedVector2Array)[e])
		lists[m] = out
		if not along.is_empty():
			along[m] = out_along
