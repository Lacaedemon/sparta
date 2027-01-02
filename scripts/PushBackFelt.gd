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
## native/src/ copies this in C++ (native/README.md): change both together.
static func _stopped(c: Crowd, pairs: PackedInt32Array, cut: PackedByteArray) -> void:
	for k in range(0, pairs.size(), 2):
		for side in range(2):
			if cut[k + side] == 1:
				_note(c, pairs[k + side], pairs[k + 1 - side])


## Note in `c` that each man of the pairs of `pairs` whose bodies touch once they have settled
## (within the touching distance, give or take the roundoff in where each of the two stands,
## PushBackTouch._roundoff) felt the other.
## native/src/ copies this in C++ (native/README.md): change both together.
static func _touching(c: Crowd, pairs: PackedInt32Array) -> void:
	var native: RefCounted = NativeSim.push_back()
	if native != null:
		native.touching(c, pairs)
		return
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
## by their index in it: Unit._sim_felt.
static func _scatter(bodies: Array[Unit], c: Crowd) -> void:
	var first := PackedInt32Array([0])   # each unit's first man in the crowd, and then its size
	for u in bodies:
		first.append(first[-1] + u._sim_soldier_pos.size())
	var native: RefCounted = NativeSim.push_back()
	var felt: Array = _lists(c, first) if native == null else native.felt_lists(c, first)
	for g in range(bodies.size()):
		bodies[g]._sim_felt = felt[g]


## Unit by unit of `c`, each man's list of whom he felt, `first` being each unit's first man.
## native/src/ copies this in C++ (native/README.md): change both together.
static func _lists(c: Crowd, first: PackedInt32Array) -> Array:
	var felt: Array = []
	for g in range(first.size() - 1):
		var each: Array = []
		for i in range(first[g + 1] - first[g]):
			each.append(PackedInt32Array())
		felt.append(each)
	for q in range(0, c.felt_by.size(), 2):
		var g: int = c.group[c.felt_by[q]]
		var mine: PackedInt32Array = felt[g][c.felt_by[q] - first[g]]
		var him: int = c.felt_by[q + 1] - first[g]
		if not mine.has(him):
			mine.append(him)
			felt[g][c.felt_by[q] - first[g]] = mine
	return felt


## Close `unit`'s felt lists (Unit._sim_felt) up over man `dead`, who falls (SoldierMelee.reap): his
## own list goes, every other man forgets him, and each comrade above him is renumbered one down, as
## every per-man array closes up over him.
static func forget(unit: Unit, dead: int) -> void:
	unit._sim_felt.remove_at(dead)
	for m in range(unit._sim_felt.size()):
		var out := PackedInt32Array()
		for j in (unit._sim_felt[m] as PackedInt32Array):
			if j != dead:
				out.append(j - 1 if j > dead else j)
		unit._sim_felt[m] = out
