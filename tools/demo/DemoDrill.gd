class_name DemoDrill
extends RefCounted
## The men of an explicatio or duplicatio drill judged by what the drill gives each of them:
## whom he follows, his place off that man (to his right, behind him) in the front he steers by,
## and whether he waits in his old file for the word to go. DemoRelational reads the finished
## grid, which no man of a drill under way stands in yet, so it leaves these men out. The place
## is read from the man he follows where that man stands, never from a point of the ground.
## Pure, and a leaf: the analyzer loads it without the game's scripts.


## Per man of `pos`, how far (wu) he stands from the place `drill` (DemoState.drill_dealt) gives
## him off the man he follows; 0 for a man who follows nobody or waits in his old file, who is
## where the drill has him.
static func off_place(pos: Array, drill: Dictionary) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(pos.size())
	var leaders: Array = drill.get("leaders", [])
	if leaders.size() != pos.size():
		return out
	var waiting: Array = drill.get("waiting", [])
	for i in range(pos.size()):
		var j: int = int(leaders[i])
		if j < 0 or j >= pos.size() or (i < waiting.size() and int(waiting[i]) != 0):
			continue
		var front := Vector2(drill["fronts"][i][0], drill["fronts"][i][1])
		var off := Vector2(drill["offsets"][i][0], drill["offsets"][i][1])
		var place: Vector2 = _at(pos, j) + Vector2(-front.y, front.x) * off.x - front * off.y
		out[i] = _at(pos, i).distance_to(place)
	return out


## The most men found standing out of their places in a drill that has stalled, over the samples of
## one unit: `ticks`, the men's positions `pos` and the `drills` (DemoState.drill_dealt) at each. The drill has
## stalled while no man moves more than `still` (wu) from where he stood when the stall began, for
## `seconds` at `tps` ticks a second. Then nobody is walking and no man's leader is about to make
## room for him, so a man more than `tolerance` (wu) from the place his leader gives him is not on
## his way there. A sample with no drill, or a man fewer, ends the stall. `readings` gets [tick, men out
## of place, whether any is] for each sample judged.
static func stalled_out_of_place(ticks: Array, pos: Array, drills: Array, tolerance: float,
		still: float, seconds: float, tps: float = 60.0, readings: Array = []) -> int:
	var worst: int = 0
	var began: int = -1
	for k in range(ticks.size()):
		if drills[k].is_empty():
			began = -1
			continue
		if began < 0 or not _all_still(pos[began], pos[k], still):
			began = k
			continue
		if float(int(ticks[k]) - int(ticks[began])) / tps < seconds:
			continue
		var out: int = 0
		for far in off_place(pos[k], drills[k]):
			out += 1 if far > tolerance else 0
		worst = maxi(worst, out)
		readings.append([ticks[k], out, out > 0])
	return worst


## Whether every man of `now` stands within `still` (wu) of where he stood in `before`.
static func _all_still(before: Array, now: Array, still: float) -> bool:
	if before.size() != now.size():
		return false
	for i in range(now.size()):
		if _at(before, i).distance_to(_at(now, i)) > still:
			return false
	return true


static func _at(pos: Array, i: int) -> Vector2:
	return Vector2(pos[i][0], pos[i][1])
