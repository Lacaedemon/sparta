class_name DressOnTheLine
extends RefCounted
## Whom a man of a block whose men keep on each other looks to for his dressing (SoldierKeeping): the
## nearest man toward the guide who stands in line. One who is behind the line or before it, still
## walking up with a reserve or knocked back, is not to be dressed on, so the men beyond him look past
## him and stand fast, and he comes up level with them once his interval is open (up_when_open).

const WorldScaleRef := preload("res://scripts/WorldScale.gd")
const NONE := SoldierKeepingPlan.NONE
## The default for Unit.dress_past: others look past a man a man's breadth before or behind the line.
const PAST: float = 0.45 * WorldScaleRef.WU_PER_M
## How a man stands, in read()'s "stands": out of the line, in line but not yet at his interval, or in
## his place, with every man he dresses by in theirs.
enum {UNREAD, OUT, IN_LINE, IN_PLACE}


## How the block's men stand, from its `keeping` (SoldierKeepingPlan.plan): "dressers", whom each
## dresses on: his dressing man, or where that man stands more than `past` before or behind his place,
## the next one toward the guide, and so on to the guide, who stands in his; and "stands", one of the
## above for each. A man whose leader is out of the line dresses on nobody: he covers behind him. The
## rest are as for SoldierKeeping.places.
## native/src/ copies this in C++ (native/README.md): change both together.
static func read(bodies: PackedVector2Array, facings: PackedVector2Array,
		files: PackedInt32Array, ranks: PackedInt32Array, keeping: Dictionary,
		file_pitch: float, rank_pitch: float, past: float) -> Dictionary:
	var next: PackedInt32Array = keeping["dressers"]
	var leaders: PackedInt32Array = keeping["leaders"]
	var native: RefCounted = NativeSim.keeping()
	if native != null:
		native.read_men(facings, files, ranks, leaders, next)
		return native.dressing(bodies, file_pitch, rank_pitch, past)
	var out: PackedInt32Array = next.duplicate()
	var stands := PackedByteArray()
	stands.resize(next.size())
	for i in range(next.size()):
		# Read the man ahead of him and the men between him and the guide first.
		var waiting: Array[int] = [i]
		while not waiting.is_empty():
			var m: int = waiting[-1]
			var on: int = next[m]
			if stands[m] == UNREAD and leaders[m] != NONE and stands[leaders[m]] == UNREAD:
				waiting.append(leaders[m])
				continue
			if stands[m] == UNREAD and on != NONE and stands[on] == UNREAD:
				waiting.append(on)
				continue
			waiting.pop_back()
			if stands[m] != UNREAD:
				continue
			if leaders[m] != NONE and stands[leaders[m]] == OUT:
				out[m] = NONE   # he covers behind his leader, and comes up with him
				stands[m] = OUT
				continue
			while on != NONE and stands[on] == OUT and next[on] != NONE:
				on = next[on]
			out[m] = on
			var off: Vector2 = bodies[m] - SoldierKeeping.place_of(m, leaders[m], on, bodies, facings,
					files, ranks, file_pitch, rank_pitch)
			if absf(off.dot(facings[on if on != NONE else m].normalized())) > past:
				stands[m] = OUT
			elif off.length() > past or on != NONE and stands[on] != IN_PLACE:
				stands[m] = IN_LINE
			else:
				stands[m] = IN_PLACE
	return {"dressers": out, "stands": stands}


## The block's men's `places`, but for a file leader behind the line: he comes up into his interval
## only once it is open, with the men on both sides of it in their places and he himself behind it.
## Till then he goes across behind the others until it lies before him, and no nearer the line than
## `clear`, behind the last of them. Going up sooner he would walk among files that are still opening,
## and stand shut in there. One farther behind, cut off from them, comes up that far as he goes across:
## going across first, he would walk into whoever kept him back. `line` is what read() gave.
static func up_when_open(places: PackedVector2Array, bodies: PackedVector2Array,
		facings: PackedVector2Array, files: PackedInt32Array, leaders: PackedInt32Array,
		line: Dictionary, past: float, clear: float) -> PackedVector2Array:
	var on_whom: PackedInt32Array = line["dressers"]
	var stands: PackedByteArray = line["stands"]
	# The man in line next beyond each man, on the left of him and on the right, away from the guide.
	var beyond: Dictionary = {}
	for i in range(places.size()):
		if leaders[i] == NONE and on_whom[i] != NONE and stands[i] != OUT:
			beyond[Vector2i(on_whom[i], signi(files[i] - files[on_whom[i]]))] = i
	var out: PackedVector2Array = places.duplicate()
	for i in range(places.size()):
		var on: int = on_whom[i]
		if leaders[i] != NONE or on == NONE or stands[i] != OUT:
			continue
		var front: Vector2 = facings[on].normalized()
		var way: Vector2 = places[i] - bodies[i]
		var across: Vector2 = way - front * way.dot(front)
		if way.dot(front) <= past:
			continue   # before the line: he falls back into it
		var far: int = beyond.get(Vector2i(on, signi(files[i] - files[on])), NONE)
		var open: bool = stands[on] == IN_PLACE and (far == NONE or stands[far] == IN_PLACE)
		if not open or across.length() > past:
			out[i] = bodies[i] + across + front * maxf(0.0, way.dot(front) - clear)
	return out
