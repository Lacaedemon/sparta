class_name LeavesRoom
## How far the files of an explicatio open where rock or a standing friend bars a wing (GroundTaken). A file
## leader sees what bars it beyond him and the files between, and opens only so far that each of them has
## its file pitch, so nobody is pressed against it. Where that leaves less than two pitches between two old files, the men who would
## step into the interval have no ground there, and they stay in their file. The manuals have a file "moue
## on till the first distance recouered" (Bingham's note on Aelian 33, Tactiks of Aelian, 1616, p. 142) and
## say nothing of ground that lacks it: this is the sim's own reading. Pure but for the ground it reads.

## A gap this little short of its pitches still counts as whole, a share of the file pitch.
const NEAR := 0.05


## Lay `plan` (UnitFormation.explicatio_follow_plan) on the ground `unit` has: the leaders of the files that
## stay dress nearer each other where their wing is barred. `stand` is the ground of the guide, the leader
## of `stand_file`. Adds "shut", a set of the old files whose men stay in their file. With `opening`, the plan
## (DuplicatioDrill.follow_plan) opens a close block out to drill: every file stays and none is shut.
static func lay(plan: Dictionary, unit: Unit, stand_file: int, stand: Vector2, opening: bool = false) -> Dictionary:
	plan["shut"] = {}
	var taken: Array[KeepOffBox] = GroundTaken.by(unit, unit.file_pitch_wu())
	var ids: PackedInt32Array = unit._sim_soldier_file
	var leaders: PackedInt32Array = plan["leaders"]
	if taken.is_empty() or leaders.size() != ids.size():
		return plan
	var heads: Dictionary = {}
	for i in range(ids.size()):
		if unit._sim_soldier_rank[i] == 0 and (opening or _stays(unit, ids[i])):
			heads[ids[i]] = i
	if not heads.has(stand_file):
		return plan
	var files: Array = heads.keys()
	files.sort()
	var pitch: float = unit.file_pitch_wu()
	# Out to the furthest file of either wing and the interval beyond it.
	var reach: float = (maxi(files[-1] - stand_file, stand_file - files[0]) + 1) * pitch
	var ends := Vector2(-_open(unit, taken, stand, -1.0, reach), _open(unit, taken, stand, 1.0, reach))
	if ends.y - ends.x >= 2.0 * reach:
		return plan   # open ground on both sides
	var at: Dictionary = off_guide(files, stand_file, pitch, ends)
	var offsets: PackedVector2Array = plan["offsets"]
	for f: int in files:
		var ahead: int = leaders[heads[f]]
		if ahead >= 0 and at.has(ids[ahead]):
			offsets[heads[f]].x = at[f] - at[ids[ahead]]
	plan["offsets"] = offsets
	for n in range(0 if opening else files.size()):
		var right: bool = UnitFormation.explicatio_opens_right(files[n] / 2, unit._explicatio_lane_split,
				unit._explicatio_inward)
		var next: int = n + (1 if right else -1)
		var wall: bool = next < 0 or next >= files.size()
		var far: float = (ends.y if right else ends.x) if wall else at[files[next]]
		if absf(far - at[files[n]]) < pitch * ((1.0 if wall else 2.0) - NEAR):
			plan["shut"][files[n] / 2] = true
	return plan


## How far to the guide's right the leader of each of `files` (sorted, `stand_file` the guide's) opens at a
## file pitch of `pitch`, his wing barred `ends.x` to the guide's left (below 0) and `ends.y` to the right: to
## his place by the deal, or short of it, so that the files beyond him have a pitch each.
static func off_guide(files: Array, stand_file: int, pitch: float, ends: Vector2) -> Dictionary:
	var at: Dictionary = {}
	var mine: int = files.find(stand_file)
	for n in range(files.size()):
		var side: float = signf(n - mine)
		var ground: float = ends.y if n > mine else -ends.x
		var beyond: int = files.size() - 1 - n if n > mine else n
		var out: int = absi(n - mine)
		# With less than a pitch for each, they share the ground alike.
		var each: float = minf(pitch, ground / maxf(out + beyond, 1.0))
		at[files[n]] = side * minf(absf(files[n] - stand_file) * pitch, ground - beyond * each)
	return at


static func _stays(unit: Unit, f: int) -> bool:
	return UnitFormation.explicatio_file_stays(f, unit._explicatio_lane_split, unit._explicatio_inward)


## How far from `stand` to that `side` (1 right, -1 left) of `unit` the ground is clear of `taken`, up
## to `reach`, as deep as its men stand behind the guide. The ground its files already stand on is theirs:
## a friend who comes up beside them later sends none of them back.
static func _open(unit: Unit, taken: Array[KeepOffBox], stand: Vector2, side: float, reach: float) -> float:
	var front: Vector2 = unit.facing.normalized()
	var out: Vector2 = SoldierFollow.right_of(front) * side
	var deep: float = 0.0
	var theirs: float = 0.0
	for i in range(unit.soldiers):
		var off: Vector2 = unit._sim_soldier_pos[i] - stand
		deep = maxf(deep, -off.dot(front))
		theirs = maxf(theirs, off.dot(out)) if unit._sim_soldier_rank[i] == 0 else theirs
	var tail: Vector2 = stand - front * maxf(deep, 1.0)
	var near: Vector2 = out * minf(theirs, reach)
	var ground := PackedVector2Array([stand + near, stand + out * reach, tail + out * reach, tail + near])
	var clear: float = reach
	for box: KeepOffBox in taken:
		for piece in Geometry2D.intersect_polygons(box.corners(), ground):
			for p in piece:
				clear = minf(clear, (p - stand).dot(out))
	return clear
